package com.aether.aether_browser

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper

/**
 * Lightweight Android Foreground Service with native MediaSession token
 * that keeps YouTube & web media playing smoothly in the background or with
 * the screen turned off, with Android 11+ Quick Settings & lock-screen controls.
 */
class MediaPlaybackService : Service() {

    companion object {
        const val CHANNEL_ID = "aether_media_playback"
        const val NOTIFICATION_ID = 4102
        private const val IDLE_STOP_DELAY_MS = 3L * 60L * 1000L

        const val ACTION_START_OR_UPDATE = "com.aether.aether_browser.MEDIA_UPDATE"
        const val ACTION_PLAY_PAUSE = "com.aether.aether_browser.MEDIA_PLAY_PAUSE"
        const val ACTION_SEEK_BACK = "com.aether.aether_browser.MEDIA_SEEK_BACK"
        const val ACTION_SEEK_FWD = "com.aether.aether_browser.MEDIA_SEEK_FWD"
        const val ACTION_STOP = "com.aether.aether_browser.MEDIA_STOP"

        const val EXTRA_TITLE = "title"
        const val EXTRA_ARTIST = "artist"
        const val EXTRA_IS_PLAYING = "isPlaying"

        @Volatile
        var controlCallback: ((String) -> Unit)? = null

        @Volatile
        private var isRunning: Boolean = false

        fun updateNotification(
            context: Context,
            title: String,
            artist: String,
            isPlaying: Boolean
        ) {
            try {
                // Never cold-start a foreground service just to show a paused state
                if (!isPlaying && !isRunning) return
                val intent = Intent(context, MediaPlaybackService::class.java).apply {
                    action = ACTION_START_OR_UPDATE
                    putExtra(EXTRA_TITLE, title.ifBlank { "Aether Media" })
                    putExtra(EXTRA_ARTIST, artist.ifBlank { "Playing in background" })
                    putExtra(EXTRA_IS_PLAYING, isPlaying)
                }
                if (isPlaying && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (_: Exception) {}
        }

        fun stopService(context: Context) {
            try {
                context.stopService(Intent(context, MediaPlaybackService::class.java))
            } catch (_: Exception) {}
        }
    }

    private var mediaSession: MediaSession? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val idleStopRunnable = Runnable {
        try {
            controlCallback?.invoke("idleCleanup")
            mediaSession?.isActive = false
            stopForeground(STOP_FOREGROUND_REMOVE)
            getSystemService(NotificationManager::class.java)?.cancel(NOTIFICATION_ID)
        } catch (_: Exception) {}
        stopSelf()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        ensureChannel()
        mediaSession = MediaSession(this, "AetherMediaSession").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() {
                    mainHandler.removeCallbacks(idleStopRunnable)
                    controlCallback?.invoke("play")
                }

                override fun onPause() {
                    controlCallback?.invoke("pause")
                }

                override fun onStop() {
                    mainHandler.removeCallbacks(idleStopRunnable)
                    controlCallback?.invoke("stop")
                }

                override fun onRewind() {
                    controlCallback?.invoke("seekBack")
                }

                override fun onFastForward() {
                    controlCallback?.invoke("seekForward")
                }
            })
            isActive = true
        }
    }

    override fun onDestroy() {
        isRunning = false
        mainHandler.removeCallbacks(idleStopRunnable)
        try {
            mediaSession?.isActive = false
            mediaSession?.release()
        } catch (_: Exception) {}
        mediaSession = null
        super.onDestroy()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PLAY_PAUSE -> {
                mainHandler.removeCallbacks(idleStopRunnable)
                controlCallback?.invoke("togglePlayPause")
            }
            ACTION_SEEK_BACK -> controlCallback?.invoke("seekBack")
            ACTION_SEEK_FWD -> controlCallback?.invoke("seekForward")
            ACTION_STOP -> {
                mainHandler.removeCallbacks(idleStopRunnable)
                controlCallback?.invoke("stop")
                mediaSession?.isActive = false
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_START_OR_UPDATE -> {
                val title = intent.getStringExtra(EXTRA_TITLE) ?: "Aether Media"
                val artist = intent.getStringExtra(EXTRA_ARTIST) ?: "Background playback"
                val isPlaying = intent.getBooleanExtra(EXTRA_IS_PLAYING, true)
                mediaSession?.isActive = true
                updateSessionState(title, artist, isPlaying)
                val notification = buildNotification(title, artist, isPlaying)
                if (isPlaying) {
                    mainHandler.removeCallbacks(idleStopRunnable)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        startForeground(
                            NOTIFICATION_ID,
                            notification,
                            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                        )
                    } else {
                        startForeground(NOTIFICATION_ID, notification)
                    }
                } else {
                    stopForeground(STOP_FOREGROUND_DETACH)
                    val nm = getSystemService(NotificationManager::class.java)
                    nm.notify(NOTIFICATION_ID, notification)
                    // Automatically wind down service & MediaSession if left paused for 3 minutes
                    mainHandler.removeCallbacks(idleStopRunnable)
                    mainHandler.postDelayed(idleStopRunnable, IDLE_STOP_DELAY_MS)
                }
            }
        }
        return START_NOT_STICKY
    }

    private fun updateSessionState(title: String, artist: String, isPlaying: Boolean) {
        val ms = mediaSession ?: return
        ms.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, artist)
                .build()
        )
        val actions = PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_REWIND or
            PlaybackState.ACTION_FAST_FORWARD or
            PlaybackState.ACTION_STOP
        val state = if (isPlaying) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED
        ms.setPlaybackState(
            PlaybackState.Builder()
                .setActions(actions)
                .setState(state, PlaybackState.PLAYBACK_POSITION_UNKNOWN, if (isPlaying) 1.0f else 0f)
                .build()
        )
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Media Playback",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Background audio & YouTube playback controls"
                    setShowBadge(false)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun serviceAction(action: String, reqCode: Int): PendingIntent {
        val intent = Intent(this, MediaPlaybackService::class.java).setAction(action)
        return PendingIntent.getService(
            this,
            reqCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun buildNotification(
        title: String,
        artist: String,
        isPlaying: Boolean
    ): Notification {
        val openAppIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPending = PendingIntent.getActivity(
            this,
            0,
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val playPauseIcon = if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play
        val playPauseLabel = if (isPlaying) "Pause" else "Play"

        val style = Notification.MediaStyle()
            .setShowActionsInCompactView(0, 1, 2)
        mediaSession?.sessionToken?.let { style.setMediaSession(it) }

        return Notification.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(artist)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentIntent(contentPending)
            .setOngoing(isPlaying)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_media_rew,
                    "-10s",
                    serviceAction(ACTION_SEEK_BACK, 1)
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    playPauseIcon,
                    playPauseLabel,
                    serviceAction(ACTION_PLAY_PAUSE, 2)
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_media_ff,
                    "+10s",
                    serviceAction(ACTION_SEEK_FWD, 3)
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_menu_close_clear_cancel,
                    "Stop",
                    serviceAction(ACTION_STOP, 4)
                ).build()
            )
            .setStyle(style)
            .build()
    }
}
