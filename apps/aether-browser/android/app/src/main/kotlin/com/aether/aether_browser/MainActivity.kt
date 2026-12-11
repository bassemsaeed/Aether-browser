package com.aether.aether_browser

import android.Manifest
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.drawable.Icon
import android.os.Build
import android.util.Rational
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        private const val ACTION_PIP_CONTROL = "com.aether.aether_browser.PIP_CONTROL"
        private const val EXTRA_PIP_CMD = "cmd"
        private const val REQ_POST_NOTIFICATIONS = 4103
    }

    private var engineController: GeckoEngineController? = null
    private var activeFlutterEngine: FlutterEngine? = null
    private var flutterUiDisplayListener: FlutterUiDisplayListener? = null
    private var pipReceiverRegistered = false
    private var requestedNotifPermission = false

    private val pipReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val cmd = intent?.getStringExtra(EXTRA_PIP_CMD) ?: return
            engineController?.handleMediaControl(cmd)
            if (isInPictureInPictureMode) {
                updatePipParams()
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        activeFlutterEngine = flutterEngine

        val controller = GeckoEngineController(
            appContext = applicationContext,
            pipHost = object : GeckoEngineController.PipHost {
                override fun enterPip(aspectWidth: Int, aspectHeight: Int): Boolean {
                    return enterVideoPipMode(aspectWidth, aspectHeight)
                }

                override fun updateAutoPip(enabled: Boolean, aspectWidth: Int, aspectHeight: Int) {
                    updatePipParams(enabled, aspectWidth, aspectHeight)
                }

                override fun ensureNotificationPermission() {
                    requestNotificationPermissionIfNeeded()
                }
            }
        )
        engineController = controller

        val initialUrl = extractViewIntentUrl(intent)
        if (initialUrl != null) {
            controller.setInitialIntentUrl(initialUrl)
            // Deep-link launch: initialize and warm up GeckoRuntime immediately.
            controller.eagerInitForDeepLink()
        } else {
            // Normal Start Page launch: defer GeckoRuntime creation + warmUp until after
            // Flutter paints its first frame so TTID is never blocked on libxul.so/child forks.
            val listener = object : FlutterUiDisplayListener {
                override fun onFlutterUiDisplayed() {
                    flutterEngine.renderer.removeIsDisplayingFlutterUiListener(this)
                    if (flutterUiDisplayListener === this) {
                        flutterUiDisplayListener = null
                    }
                    controller.schedulePostFirstFrameWarmUp()
                }

                override fun onFlutterUiNoLongerDisplayed() {}
            }
            flutterUiDisplayListener = listener
            flutterEngine.renderer.addIsDisplayingFlutterUiListener(listener)
        }

        flutterEngine.platformViewsController.registry.registerViewFactory(
            "com.aether.browser/gecko_view",
            GeckoPlatformViewFactory(controller)
        )

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.aether.browser/engine"
        ).setMethodCallHandler(controller)

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.aether.browser/events"
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                controller.setEventSink(events)
            }

            override fun onCancel(arguments: Any?) {
                controller.setEventSink(null)
            }
        })
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !requestedNotifPermission) {
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                requestedNotifPermission = true
                try {
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_POST_NOTIFICATIONS)
                } catch (_: Exception) {}
            }
        }
    }

    override fun onStart() {
        super.onStart()
        if (!pipReceiverRegistered) {
            val filter = IntentFilter(ACTION_PIP_CONTROL)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(pipReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                @Suppress("UnspecifiedRegisterReceiverFlag")
                registerReceiver(pipReceiver, filter)
            }
            pipReceiverRegistered = true
        }
    }

    override fun onResume() {
        super.onResume()
        engineController?.onActivityResumed(isInPictureInPictureMode)
    }

    override fun onPause() {
        val ctrl = engineController
        if (ctrl != null) {
            if (isInPictureInPictureMode) {
                ctrl.onActivityPausedInPip()
            } else if (ctrl.shouldAutoEnterPip()) {
                // Android 12+ auto-PiP (setAutoEnterEnabled) can skip onUserLeaveHint() and call
                // onPause() moments before isInPictureInPictureMode flips true.
                ctrl.prepareForPip()
            }
        }
        super.onPause()
    }

    override fun onStop() {
        super.onStop()
        engineController?.onActivityStopped(isInPictureInPictureMode)
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        engineController?.onTrimMemory(level)
    }

    override fun onDestroy() {
        flutterUiDisplayListener?.let { listener ->
            try {
                activeFlutterEngine?.renderer?.removeIsDisplayingFlutterUiListener(listener)
            } catch (_: Exception) {}
            flutterUiDisplayListener = null
        }
        activeFlutterEngine = null
        if (pipReceiverRegistered) {
            try {
                unregisterReceiver(pipReceiver)
            } catch (_: Exception) {}
            pipReceiverRegistered = false
        }
        engineController?.dispose()
        engineController = null
        super.onDestroy()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        val ctrl = engineController ?: return
        if (ctrl.shouldAutoEnterPip()) {
            ctrl.prepareForPip()
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
                enterVideoPipMode(ctrl.videoAspectWidth, ctrl.videoAspectHeight)
            }
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        val isStarted = lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)
        engineController?.onPipModeChanged(isInPictureInPictureMode, isStarted)
        if (isInPictureInPictureMode) {
            updatePipParams()
        }
    }

    private fun buildPipParams(
        autoEnter: Boolean = engineController?.shouldAutoEnterPip() == true,
        width: Int = engineController?.videoAspectWidth ?: 16,
        height: Int = engineController?.videoAspectHeight ?: 9
    ): PictureInPictureParams {
        val safeW = width.coerceAtLeast(1)
        val safeH = height.coerceAtLeast(1)
        val ratio = (safeW.toFloat() / safeH.toFloat()).coerceIn(0.45f, 2.35f)
        val rational = Rational((ratio * 100).toInt(), 100)

        val isPlaying = engineController?.isMediaPlaying == true
        val actions = listOf(
            createPipAction(
                android.R.drawable.ic_media_rew,
                "Rewind 10s",
                "seekBack",
                101
            ),
            createPipAction(
                if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                if (isPlaying) "Pause" else "Play",
                "togglePlayPause",
                102
            ),
            createPipAction(
                android.R.drawable.ic_media_ff,
                "Forward 10s",
                "seekForward",
                103
            )
        )

        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(rational)
            .setActions(actions)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(autoEnter)
            builder.setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    private fun createPipAction(
        iconRes: Int,
        title: String,
        cmd: String,
        requestCode: Int
    ): RemoteAction {
        val intent = Intent(ACTION_PIP_CONTROL)
            .setPackage(packageName)
            .putExtra(EXTRA_PIP_CMD, cmd)
        val pending = PendingIntent.getBroadcast(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return RemoteAction(
            Icon.createWithResource(this, iconRes),
            title,
            title,
            pending
        )
    }

    private fun updatePipParams(
        autoEnter: Boolean = engineController?.shouldAutoEnterPip() == true,
        width: Int = engineController?.videoAspectWidth ?: 16,
        height: Int = engineController?.videoAspectHeight ?: 9
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                setPictureInPictureParams(buildPipParams(autoEnter, width, height))
            } catch (_: Exception) {}
        }
    }

    private fun enterVideoPipMode(width: Int, height: Int): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return try {
            engineController?.prepareForPip()
            val autoEnter = engineController?.shouldAutoEnterPip() == true
            val entered = enterPictureInPictureMode(buildPipParams(autoEnter, width, height))
            if (!entered) {
                engineController?.cancelPrepareForPip()
            }
            entered
        } catch (_: Exception) {
            engineController?.cancelPrepareForPip()
            false
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        extractViewIntentUrl(intent)?.let { url ->
            engineController?.notifyExternalIntentUrl(url)
        }
    }

    private fun extractViewIntentUrl(intent: Intent?): String? {
        if (intent?.action == Intent.ACTION_VIEW) {
            val data = intent.dataString
            if (!data.isNullOrBlank() &&
                (data.startsWith("http://", ignoreCase = true) ||
                    data.startsWith("https://", ignoreCase = true))
            ) {
                return data
            }
        }
        return null
    }
}
