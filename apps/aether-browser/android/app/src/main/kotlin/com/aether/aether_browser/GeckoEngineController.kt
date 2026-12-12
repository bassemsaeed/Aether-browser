package com.aether.aether_browser

import android.app.DownloadManager
import android.content.BroadcastReceiver
import android.content.ComponentCallbacks2
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.database.Cursor
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Log
import android.view.View
import android.webkit.URLUtil
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import org.mozilla.gecko.GeckoNetworkManager
import org.mozilla.gecko.GeckoThread
import org.mozilla.geckoview.AllowOrDeny
import org.mozilla.geckoview.ContentBlocking
import org.mozilla.geckoview.GeckoResult
import org.mozilla.geckoview.GeckoRuntime
import org.mozilla.geckoview.GeckoRuntimeSettings
import org.mozilla.geckoview.GeckoSession
import org.mozilla.geckoview.GeckoSessionSettings
import org.mozilla.geckoview.GeckoView
import org.mozilla.geckoview.MediaSession
import org.mozilla.geckoview.StorageController
import org.mozilla.geckoview.WebExtension
import org.mozilla.geckoview.WebExtensionController
import org.mozilla.geckoview.WebResponse
import java.io.File
import java.io.FileOutputStream
import java.io.InputStream
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

class GeckoEngineController(
    private val appContext: Context,
    private var pipHost: PipHost? = null
) : MethodChannel.MethodCallHandler {

    interface PipHost {
        fun enterPip(aspectWidth: Int, aspectHeight: Int): Boolean
        fun updateAutoPip(enabled: Boolean, aspectWidth: Int, aspectHeight: Int)
        fun ensureNotificationPermission()
        fun launchFilePicker(mimeTypes: Array<String>, allowMultiple: Boolean, onResult: (Array<Uri>?) -> Unit)
        fun requestRuntimePermissions(permissions: Array<String>, onResult: (Boolean) -> Unit)
        fun printPdfStream(jobName: String, inputStream: InputStream): Boolean
    }

    companion object {
        private const val TAG = "AetherGecko"
        private const val CORE_EXT_ID = "aether-core@aether.browser"
        private const val CORE_EXT_URI = "resource://android/assets/aether_core_ext/"
        private const val PREFS_NAME = "aether_native_prefs"
        private const val PREF_DOH_MODE = "doh_mode"
        private const val PREF_DOH_URI = "doh_uri"
        private const val BLOCKED_BATCH_INTERVAL_MS = 450L
        private const val SLEEP_FLUSH_TIMEOUT_MS = 1500L

        @Volatile
        private var sharedRuntime: GeckoRuntime? = null

        fun resolveDohConfig(mode: String, customUrl: String? = null): Pair<Int, String> {
            return when (mode.lowercase()) {
                "off" -> GeckoRuntimeSettings.TRR_MODE_OFF to ""
                "quad9" -> GeckoRuntimeSettings.TRR_MODE_FIRST to "https://dns.quad9.net/dns-query"
                "adguard" -> GeckoRuntimeSettings.TRR_MODE_FIRST to "https://dns.adguard-dns.com/dns-query"
                "custom" -> {
                    val uri = customUrl?.trim().orEmpty()
                    if (uri.startsWith("https://")) {
                        GeckoRuntimeSettings.TRR_MODE_FIRST to uri
                    } else {
                        GeckoRuntimeSettings.TRR_MODE_FIRST to "https://mozilla.cloudflare-dns.com/dns-query"
                    }
                }
                else -> GeckoRuntimeSettings.TRR_MODE_FIRST to "https://mozilla.cloudflare-dns.com/dns-query"
            }
        }

        fun getOrCreateRuntime(context: Context): GeckoRuntime {
            return sharedRuntime ?: synchronized(this) {
                sharedRuntime ?: run {
                    val appCtx = context.applicationContext
                    val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    val savedDohMode = prefs.getString(PREF_DOH_MODE, "cloudflare") ?: "cloudflare"
                    val savedDohUri = prefs.getString(PREF_DOH_URI, "") ?: ""
                    val (trrMode, trrUri) = resolveDohConfig(savedDohMode, savedDohUri)

                    val cbSettings = ContentBlocking.Settings.Builder()
                        .antiTracking(ContentBlocking.AntiTracking.STRICT)
                        .safeBrowsing(ContentBlocking.SafeBrowsing.DEFAULT)
                        .cookieBehavior(ContentBlocking.CookieBehavior.ACCEPT_FIRST_PARTY_AND_ISOLATE_OTHERS)
                        .cookieBehaviorPrivateMode(ContentBlocking.CookieBehavior.ACCEPT_FIRST_PARTY_AND_ISOLATE_OTHERS)
                        .enhancedTrackingProtectionLevel(ContentBlocking.EtpLevel.STRICT)
                        .strictSocialTrackingProtection(true)
                        .queryParameterStrippingEnabled(true)
                        .queryParameterStrippingPrivateBrowsingEnabled(true)
                        .build()

                    val settingsBuilder = GeckoRuntimeSettings.Builder()
                        .contentBlocking(cbSettings)
                        .extensionsProcessEnabled(true)
                        .extensionsWebAPIEnabled(true)
                        .globalPrivacyControlEnabled(true)
                        .lowMemoryDetection(true)
                        .webFontsEnabled(true)
                        .aboutConfigEnabled(true)
                        .glMsaaLevel(0)
                        .largeKeepaliveFactor(3)
                        .allowInsecureConnections(GeckoRuntimeSettings.HTTPS_ONLY)
                        .preferredColorScheme(GeckoRuntimeSettings.COLOR_SCHEME_DARK)
                        .debugLogging(BuildConfig.DEBUG)
                        .consoleOutput(false)
                        .trustedRecursiveResolverMode(trrMode)

                    if (trrUri.isNotEmpty()) {
                        settingsBuilder.trustedRecursiveResolverUri(trrUri)
                    }

                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        settingsBuilder.appZygoteProcessEnabled(true)
                    }

                    GeckoRuntime.create(appCtx, settingsBuilder.build()).also { rt ->
                        rt.settings.setFetchPriorityEnabled(true)
                        rt.settings.setParallelMarkingEnabled(true)
                        sharedRuntime = rt
                    }
                }
            }
        }
    }

    private data class ManagedSession(
        val tabId: String,
        var session: GeckoSession?,
        var savedState: GeckoSession.SessionState? = null,
        var isPrivate: Boolean = false,
        var desktopMode: Boolean = false,
        var contextId: String? = null,
        var lastUrl: String = "",
        var lastScrollY: Int = 0,
        var lastActivatedAt: Long = System.currentTimeMillis(),
        var lastCanGoBack: Boolean? = null,
        var lastCanGoForward: Boolean? = null,
        var lastIsSecure: Boolean? = null,
        var pendingSleepClose: Runnable? = null,
        var sleepClosingSession: GeckoSession? = null,
        var hasDiskSavedState: Boolean = false
    )

    private data class PendingPrivacySettings(
        val etpLevel: String,
        val httpsOnly: Boolean,
        val colorScheme: String?,
        val darkPreferred: Boolean
    )

    private data class BlockedBatch(
        var count: Int = 0,
        val hosts: LinkedHashSet<String> = LinkedHashSet()
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()

    @Volatile
    private var runtimeInstance: GeckoRuntime? = null
    @Volatile
    private var runtimeWiringDone: Boolean = false
    @Volatile
    private var processObserverRegistered: Boolean = false
    @Volatile
    private var isDisposed: Boolean = false

    private val sessions = ConcurrentHashMap<String, ManagedSession>()
    private val geckoViews = ConcurrentHashMap<String, GeckoView>()
    private val extensionCache = ConcurrentHashMap<String, WebExtension>()
    private val extensionActions = ConcurrentHashMap<String, WebExtension.Action>()
    private val inFlightSleepStates = ConcurrentHashMap<String, String>()
    private val activeDownloads = ConcurrentHashMap<Long, String>()
    private val pendingDownloadPolls = ConcurrentHashMap<Long, Runnable>()

    private val sessionStateDir: File by lazy {
        File(appContext.cacheDir, "session_states").apply {
            if (!exists()) mkdirs()
        }
    }

    private val pendingInstallPrompts =
        ConcurrentHashMap<String, GeckoResult<WebExtension.PermissionPromptResponse>>()
    private val pendingJsPrompts =
        ConcurrentHashMap<String, Pair<GeckoSession.PromptDelegate.BasePrompt, GeckoResult<GeckoSession.PromptDelegate.PromptResponse>>>()

    private var activeTabId: String? = null
    private var splitTabId: String? = null
    private var glanceSession: ManagedSession? = null
    private var activePopupSession: GeckoSession? = null
    private var eventSink: EventChannel.EventSink? = null
    private var coreExtensionPort: WebExtension.Port? = null
    private var coreConfigSentOnPort: Boolean = false
    private var latestCoreConfig: JSONObject? = null
    private var pendingPrivacySettings: PendingPrivacySettings? = null
    private var pendingDohConfig: Pair<String, String?>? = null
    private var initialIntentUrl: String? = null
    private var isViewportVisible: Boolean = true
    private var viewportBgColor: Int = 0xFF0C0E14.toInt()

    // Native scroll hysteresis state (emits only discrete chromeVisibility transitions)
    private var autoHideChromeEnabled: Boolean = false
    private var chromeHidden: Boolean = false
    private var scrollDeltaAccum: Float = 0f

    // 450ms coalesced tracker/ad block telemetry per tab
    private val blockedBatches = HashMap<String, BlockedBatch>()
    private var blockedFlushScheduled: Boolean = false
    private val blockedFlushRunnable = Runnable { flushAllBlockedBatches() }

    // DownloadManager completion receiver + foreground flag
    @Volatile private var isAppInForeground: Boolean = true
    private var downloadReceiverRegistered: Boolean = false
    private val downloadCompleteReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != DownloadManager.ACTION_DOWNLOAD_COMPLETE) return
            val dmId = intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1L)
            if (dmId < 0L) return
            cancelDownloadPoll(dmId)
            val idStr = activeDownloads.remove(dmId) ?: return
            if (isDisposed) return
            ioExecutor.execute {
                querySingleDownloadOffMain(dmId, idStr, scheduleNext = false)
            }
        }
    }

    // Media & PiP state (YouTube Pro Background Play + Continuous PiP)
    private val audioManager = appContext.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
    private var audioFocusRequest: AudioFocusRequest? = null
    @Volatile private var hasAudioFocus: Boolean = false
    @Volatile private var audioFocusLostBySystem: Boolean = false
    private var activeMediaSession: MediaSession? = null
    private var activeMediaGeckoSession: GeckoSession? = null
    private var activeMediaTabId: String? = null
    private var mediaTitle: String = ""
    private var mediaArtist: String = ""
    @Volatile var isMediaPlaying: Boolean = false
        private set
    @Volatile var isMediaMuted: Boolean = false
        private set
    @Volatile var videoAspectWidth: Int = 16
        private set
    @Volatile var videoAspectHeight: Int = 9
        private set
    private var backgroundPlayEnabled: Boolean = true
    private var autoPipEnabled: Boolean = true
    @Volatile private var isInPipMode: Boolean = false
    @Volatile private var preparingForPip: Boolean = false
    @Volatile private var wasPlayingBeforePip: Boolean = false
    @Volatile private var userPausedInPip: Boolean = false
    @Volatile private var lastMediaPlayingAtMs: Long = 0L
    @Volatile private var geckoPauseCompensated: Boolean = false
    private var pipRecoveryAttempts: Int = 0
    @Volatile private var pipLastRecoveryAtMs: Long = 0L
    @Volatile private var pipPauseCommandAtMs: Long = 0L
    private var pipAutoResumedSinceEntry: Int = 0
    private var pipRecoveryRunnable: Runnable? = null

    private val pipPrepareTimeoutRunnable = Runnable {
        if (!isInPipMode && preparingForPip) {
            preparingForPip = false
            postPipModeToExtension(active = false, preparing = false)
        }
    }

    // Registered STRICTLY AFTER GeckoRuntime.create() so onPause() runs right after
    // GeckoRuntime$LifecycleListener.onPause() (~700ms after Activity.onPause()) and
    // balances GeckoThread.onPause() 1:1 without corrupting nsAppShell::sPauseCount.
    private val processLifecycleObserver = object : DefaultLifecycleObserver {
        override fun onPause(owner: LifecycleOwner) {
            if (isDisposed) return
            val keepForPip = isInPipMode || preparingForPip
            val recentlyPlaying = isMediaPlaying ||
                (!userPausedInPip && !audioFocusLostBySystem && (System.currentTimeMillis() - lastMediaPlayingAtMs < 4000L))
            val keepForBgAudio = backgroundPlayEnabled && recentlyPlaying
            if (keepForPip || keepForBgAudio) {
                compensateGeckoRuntimePause()
            }
        }

        override fun onResume(owner: LifecycleOwner) {
            geckoPauseCompensated = false
        }
    }

    init {
        MediaPlaybackService.controlCallback = { cmd ->
            runOnMain { handleMediaControl(cmd) }
        }
    }

    private fun ensureRuntimeInitialized(warmUp: Boolean = false): GeckoRuntime {
        val existing = runtimeInstance
        if (existing != null && runtimeWiringDone) {
            if (warmUp && !isDisposed) {
                try { existing.warmUp() } catch (_: Exception) {}
            }
            return existing
        }
        val rt = existing ?: getOrCreateRuntime(appContext).also { runtimeInstance = it }
        if (!runtimeWiringDone && !isDisposed) {
            runtimeWiringDone = true
            // Register ProcessLifecycleOwner observer strictly AFTER GeckoRuntime.create()
            if (!processObserverRegistered) {
                try {
                    ProcessLifecycleOwner.get().lifecycle.addObserver(processLifecycleObserver)
                    processObserverRegistered = true
                } catch (_: Exception) {}
            }
            setupExtensionController(rt)
            installCoreBuiltInExtension(rt)
            applyPendingRuntimeSettings(rt)
        }
        if (warmUp && !isDisposed) {
            try { rt.warmUp() } catch (_: Exception) {}
        }
        return rt
    }

    fun eagerInitForDeepLink() {
        if (isDisposed) return
        ensureRuntimeInitialized(warmUp = true)
    }

    fun schedulePostFirstFrameWarmUp() {
        if (isDisposed) return
        mainHandler.post {
            if (!isDisposed) {
                ensureRuntimeInitialized(warmUp = true)
            }
        }
    }

    private fun applyPendingRuntimeSettings(rt: GeckoRuntime) {
        pendingPrivacySettings?.let { p ->
            pendingPrivacySettings = null
            applyPrivacySettingsToRuntime(rt, p.etpLevel, p.httpsOnly, p.colorScheme, p.darkPreferred)
        }
        pendingDohConfig?.let { (mode, customUrl) ->
            pendingDohConfig = null
            applyDohToRuntime(rt, mode, customUrl)
        }
    }

    fun onActivityResumed(inPip: Boolean) {
        isAppInForeground = true
        if (!inPip) {
            mainHandler.removeCallbacks(pipPrepareTimeoutRunnable)
            if (preparingForPip && !isInPipMode) {
                preparingForPip = false
                postPipModeToExtension(active = false, preparing = false)
            }
        }
        // Resume progress checks for any downloads that were active before backgrounding
        if (activeDownloads.isNotEmpty() && !isDisposed) {
            for ((dmId, idStr) in activeDownloads) {
                scheduleDownloadPoll(dmId, idStr, 250L)
            }
        }
    }

    fun onActivityPausedInPip() {
        val now = System.currentTimeMillis()
        val alreadyInPip = isInPipMode
        isInPipMode = true
        preparingForPip = false
        mainHandler.removeCallbacks(pipPrepareTimeoutRunnable)
        if (!wasPlayingBeforePip) {
            wasPlayingBeforePip = isMediaPlaying || (now - lastMediaPlayingAtMs < 3500L)
        }
        val session = activeMediaGeckoSession ?: activeTabId?.let { sessions[it]?.session }
        if (session != null) {
            setSessionMediaKeepAlive(session, true)
            try {
                session.setActive(true)
                session.setPriorityHint(GeckoSession.PRIORITY_HIGH)
            } catch (_: Exception) {}
        }
        if (!alreadyInPip) {
            postPipModeToExtension(active = true, preparing = false)
        }
    }

    fun onActivityStopped(inPip: Boolean) {
        if (!inPip) {
            isAppInForeground = false
        }
    }

    fun onTrimMemory(level: Int) {
        if (isDisposed) return
        // ComponentCallbacks2 uses two distinct numeric scales:
        // running (5, 10, 15) and background LRU (20, 40, 60, 80).
        // Match exact constants so TRIM_MEMORY_UI_HIDDEN (20) does not fall into RUNNING_CRITICAL (15).
        val maxWarmToKeep = when (level) {
            ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL,
            ComponentCallbacks2.TRIM_MEMORY_COMPLETE -> 0
            ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW,
            ComponentCallbacks2.TRIM_MEMORY_MODERATE -> 1
            ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN,
            ComponentCallbacks2.TRIM_MEMORY_BACKGROUND -> 2
            else -> if (level > ComponentCallbacks2.TRIM_MEMORY_COMPLETE) 0 else return
        }
        runOnMain {
            if (isDisposed) return@runOnMain
            val candidates = sessions.values
                .filter { m ->
                    val s = m.session
                    s != null &&
                        s.isOpen &&
                        m.tabId != activeTabId &&
                        m.tabId != splitTabId &&
                        !(s === activeMediaGeckoSession && (isInPipMode || (isMediaPlaying && backgroundPlayEnabled)))
                }
                .sortedBy { it.lastActivatedAt }

            val toEvict = (candidates.size - maxWarmToKeep).coerceAtLeast(0)
            for (i in 0 until toEvict) {
                sleepTab(candidates[i].tabId)
            }
            // Also move any lingering in-heap savedState for non-private sleeping tabs to disk cache
            for (m in sessions.values) {
                val st = m.savedState
                if (!m.isPrivate && m.session == null && st != null) {
                    persistSessionStateToDisk(m.tabId, st)
                    m.hasDiskSavedState = true
                    m.savedState = null
                }
            }
        }
    }

    @androidx.annotation.OptIn(markerClass = [org.mozilla.geckoview.ExperimentalGeckoViewApi::class])
    fun dispose() {
        isDisposed = true
        // 1. Cancel all pending timers/runnables BEFORE posting any fallback main-thread cleanup
        mainHandler.removeCallbacksAndMessages(null)
        pipRecoveryRunnable = null
        blockedFlushScheduled = false
        blockedBatches.clear()
        pendingDownloadPolls.clear()

        // 2. Remove ProcessLifecycleOwner observer synchronously on main thread (or post after clear)
        if (processObserverRegistered) {
            processObserverRegistered = false
            if (Looper.myLooper() == Looper.getMainLooper()) {
                try {
                    ProcessLifecycleOwner.get().lifecycle.removeObserver(processLifecycleObserver)
                } catch (_: Exception) {}
            } else {
                mainHandler.post {
                    try {
                        ProcessLifecycleOwner.get().lifecycle.removeObserver(processLifecycleObserver)
                    } catch (_: Exception) {}
                }
            }
        }

        // 3. Unregister DownloadManager completion BroadcastReceiver
        unregisterDownloadReceiver()
        activeDownloads.clear()

        // 4. Close extension popup and Glance sessions
        closeExtensionPopupSession()
        closeGlance()

        // 5. Release all GeckoViews and close all open GeckoSessions
        for (view in geckoViews.values) {
            try { view.releaseSession() } catch (_: Exception) {}
        }
        geckoViews.clear()
        for (managed in sessions.values) {
            managed.pendingSleepClose = null
            val closingSleep = managed.sleepClosingSession
            managed.sleepClosingSession = null
            if (closingSleep != null) {
                try {
                    if (closingSleep.isOpen) closingSleep.close()
                } catch (_: Exception) {}
            }
            val s = managed.session
            managed.session = null
            managed.savedState = null
            if (s != null) {
                try {
                    s.sessionPictureInPicture.setKeepActive(false)
                    if (s.isOpen) s.close()
                } catch (_: Exception) {}
            }
        }
        sessions.clear()

        // 6. Complete & clear pending prompts so GeckoResults don't hang/leak
        for ((_, res) in pendingInstallPrompts) {
            try {
                res.complete(WebExtension.PermissionPromptResponse(false, false, false))
            } catch (_: Exception) {}
        }
        pendingInstallPrompts.clear()
        for ((_, pair) in pendingJsPrompts) {
            try {
                pair.second.complete(pair.first.dismiss())
            } catch (_: Exception) {}
        }
        pendingJsPrompts.clear()

        // 7. Release audio focus, service callbacks, port & IO executor
        activeMediaSession = null
        activeMediaGeckoSession = null
        activeMediaTabId = null
        isMediaPlaying = false
        abandonMediaAudioFocus()
        MediaPlaybackService.controlCallback = null
        coreExtensionPort = null
        coreConfigSentOnPort = false
        pipHost = null
        eventSink = null
        try {
            ioExecutor.shutdownNow()
        } catch (_: Exception) {}
    }

    @androidx.annotation.OptIn(markerClass = [org.mozilla.geckoview.ExperimentalGeckoViewApi::class])
    private fun setSessionMediaKeepAlive(session: GeckoSession?, keepAlive: Boolean) {
        if (session == null) return
        try {
            session.settings.suspendMediaWhenInactive = !keepAlive
            session.sessionPictureInPicture.setKeepActive(keepAlive)
        } catch (_: Exception) {}
    }

    private fun requestMediaAudioFocus(force: Boolean = false) {
        val am = audioManager ?: return
        if (hasAudioFocus && !force) return
        try {
            if (audioFocusRequest == null) {
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                    .build()
                audioFocusRequest = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                    .setAudioAttributes(attrs)
                    .setWillPauseWhenDucked(false)
                    .setOnAudioFocusChangeListener { change ->
                        when (change) {
                            AudioManager.AUDIOFOCUS_LOSS -> {
                                hasAudioFocus = false
                                audioFocusLostBySystem = true
                                cancelPipPlaybackRecovery()
                                activeMediaSession?.notifySystemAudioFocusChange(
                                    MediaSession.SYSTEM_AUDIO_FOCUS_PERMANENT_LOSS
                                )
                            }
                            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                                hasAudioFocus = false
                                audioFocusLostBySystem = true
                                cancelPipPlaybackRecovery()
                                activeMediaSession?.notifySystemAudioFocusChange(
                                    MediaSession.SYSTEM_AUDIO_FOCUS_TRANSIENT_LOSS
                                )
                            }
                            AudioManager.AUDIOFOCUS_GAIN -> {
                                hasAudioFocus = true
                                audioFocusLostBySystem = false
                                activeMediaSession?.notifySystemAudioFocusChange(
                                    MediaSession.SYSTEM_AUDIO_FOCUS_GAIN
                                )
                                if (isInPipMode && !userPausedInPip && !isMediaPlaying) {
                                    activeMediaSession?.play()
                                    postYoutubeCmd("ensurePlay")
                                }
                            }
                        }
                    }
                    .build()
            }
            val res = audioFocusRequest?.let { am.requestAudioFocus(it) }
            if (res == AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
                hasAudioFocus = true
                audioFocusLostBySystem = false
                activeMediaSession?.notifySystemAudioFocusChange(MediaSession.SYSTEM_AUDIO_FOCUS_GAIN)
            }
        } catch (_: Exception) {}
    }

    private fun abandonMediaAudioFocus() {
        hasAudioFocus = false
        audioFocusLostBySystem = false
        try {
            audioFocusRequest?.let { audioManager?.abandonAudioFocusRequest(it) }
        } catch (_: Exception) {}
    }

    /**
     * Balances GeckoRuntime$LifecycleListener.onPause() 1:1 when entering Android PiP
     * or playing background media, while demoting all non-media background tabs.
     */
    private fun compensateGeckoRuntimePause() {
        if (!geckoPauseCompensated) {
            geckoPauseCompensated = true
            try {
                GeckoNetworkManager.getInstance().start(appContext)
                GeckoThread.onResume()
            } catch (_: Exception) {}
        }

        val mediaSessionObj = activeMediaGeckoSession ?: activeTabId?.let { sessions[it]?.session }
        // Demote all non-media sessions so background tabs don't keep decoders or timers awake
        for (managed in sessions.values) {
            val s = managed.session ?: continue
            if (s !== mediaSessionObj && s.isOpen) {
                try {
                    s.settings.suspendMediaWhenInactive = true
                    s.setActive(false)
                    s.setFocused(false)
                    s.setPriorityHint(GeckoSession.PRIORITY_DEFAULT)
                } catch (_: Exception) {}
            }
        }

        if (mediaSessionObj != null) {
            setSessionMediaKeepAlive(mediaSessionObj, true)
            try {
                mediaSessionObj.setActive(true)
                mediaSessionObj.setPriorityHint(GeckoSession.PRIORITY_HIGH)
            } catch (_: Exception) {}
        }

        if (isInPipMode && !userPausedInPip && !audioFocusLostBySystem && !isMediaPlaying && wasPlayingBeforePip) {
            schedulePipPlaybackRecovery(80L)
        }
    }

    private fun cancelPipPlaybackRecovery() {
        pipRecoveryRunnable?.let { mainHandler.removeCallbacks(it) }
        pipRecoveryRunnable = null
    }

    private fun schedulePipPlaybackRecovery(delayMs: Long) {
        val now = System.currentTimeMillis()
        if (isDisposed || userPausedInPip || audioFocusLostBySystem) return
        if (now - pipPauseCommandAtMs < 1200L) return
        // Circuit breaker: max 2 consecutive recovery attempts & max 3 auto-resumes per PiP entry
        if (pipRecoveryAttempts >= 2 || pipAutoResumedSinceEntry >= 3) {
            if (backgroundPlayEnabled) {
                MediaPlaybackService.updateNotification(
                    appContext,
                    mediaTitle.ifBlank { "Paused Media" },
                    mediaArtist.ifBlank { "Aether Browser" },
                    false
                )
            }
            pipHost?.updateAutoPip(
                if (isInPipMode) autoPipEnabled else false,
                videoAspectWidth,
                videoAspectHeight
            )
            return
        }
        cancelPipPlaybackRecovery()
        val runnable = Runnable {
            pipRecoveryRunnable = null
            val tickNow = System.currentTimeMillis()
            if (isDisposed ||
                (!isInPipMode && !preparingForPip) ||
                userPausedInPip ||
                audioFocusLostBySystem ||
                isMediaPlaying ||
                (tickNow - pipPauseCommandAtMs < 1200L)
            ) {
                return@Runnable
            }
            pipRecoveryAttempts++
            pipAutoResumedSinceEntry++
            pipLastRecoveryAtMs = tickNow
            val session = activeMediaGeckoSession ?: activeTabId?.let { sessions[it]?.session }
            if (session != null) {
                setSessionMediaKeepAlive(session, true)
                try {
                    session.setActive(true)
                    session.setPriorityHint(GeckoSession.PRIORITY_HIGH)
                } catch (_: Exception) {}
            }
            if (!hasAudioFocus) {
                requestMediaAudioFocus(force = false)
            }
            // Send a single authoritative resume command (avoid dual play() + ensurePlay() double-fire)
            val ms = activeMediaSession
            if (ms != null) {
                ms.play()
            } else {
                postYoutubeCmd("ensurePlay")
            }
        }
        pipRecoveryRunnable = runnable
        mainHandler.postDelayed(runnable, delayMs)
    }

    fun shouldAutoEnterPip(): Boolean {
        if (!autoPipEnabled) return false
        val recentlyPlaying = isMediaPlaying || (System.currentTimeMillis() - lastMediaPlayingAtMs < 1500L)
        if (!recentlyPlaying) return false
        // Never auto-enter PiP into a Start Page or unrelated tab when audio is playing in a background tab!
        val currentTab = activeTabId ?: return false
        val currentUrl = sessions[currentTab]?.lastUrl ?: ""
        if (currentUrl.isEmpty() || currentUrl.startsWith("aether://")) return false
        if (activeMediaTabId != null && activeMediaTabId != currentTab) return false
        return currentUrl.contains("youtube.com", ignoreCase = true) ||
            currentUrl.contains("youtu.be", ignoreCase = true) ||
            activeMediaSession != null
    }

    private fun postPipModeToExtension(active: Boolean, preparing: Boolean = false) {
        val port = coreExtensionPort ?: return
        val msg = JSONObject().apply {
            put("type", "pipMode")
            put("active", active)
            put("preparing", preparing)
        }
        try {
            port.postMessage(msg)
        } catch (_: Exception) {}
    }

    fun prepareForPip() {
        val now = System.currentTimeMillis()
        wasPlayingBeforePip = isMediaPlaying || (now - lastMediaPlayingAtMs < 3500L)
        preparingForPip = true
        userPausedInPip = false
        pipRecoveryAttempts = 0
        pipAutoResumedSinceEntry = 0
        mainHandler.removeCallbacks(pipPrepareTimeoutRunnable)
        // Safety timeout in case OS does not actually transition into PiP (e.g., screen lock)
        mainHandler.postDelayed(pipPrepareTimeoutRunnable, 1200L)

        val session = activeMediaGeckoSession ?: activeTabId?.let { sessions[it]?.session }
        if (session != null) {
            setSessionMediaKeepAlive(session, true)
            try {
                session.setActive(true)
                session.setPriorityHint(GeckoSession.PRIORITY_HIGH)
            } catch (_: Exception) {}
        }
        if (wasPlayingBeforePip) {
            requestMediaAudioFocus(force = false)
        }
        // Pre-arm youtube_enhance.js BEFORE Android onPause/resize fires!
        postPipModeToExtension(active = true, preparing = true)
    }

    fun cancelPrepareForPip() {
        mainHandler.removeCallbacks(pipPrepareTimeoutRunnable)
        if (!isInPipMode && preparingForPip) {
            preparingForPip = false
            postPipModeToExtension(active = false, preparing = false)
        }
    }

    private fun postYoutubeCmd(cmd: String, value: Any? = null, seconds: Int? = null) {
        val port = coreExtensionPort ?: return
        val msg = JSONObject().apply {
            put("type", "youtubeCmd")
            put("cmd", cmd)
            if (value != null) put("value", value)
            if (seconds != null) put("seconds", seconds)
        }
        try {
            port.postMessage(msg)
        } catch (_: Exception) {}
    }

    fun onPipModeChanged(isInPip: Boolean, isActivityStarted: Boolean = true) {
        mainHandler.removeCallbacks(pipPrepareTimeoutRunnable)
        cancelPipPlaybackRecovery()
        val wasInPip = isInPipMode
        isInPipMode = isInPip
        preparingForPip = false
        emitEvent(mapOf("type" to "pipChanged", "active" to isInPip))
        postPipModeToExtension(active = isInPip, preparing = false)

        val session = activeMediaGeckoSession ?: activeTabId?.let { sessions[it]?.session }
        if (isInPip) {
            val shouldResume = wasPlayingBeforePip ||
                isMediaPlaying ||
                (System.currentTimeMillis() - lastMediaPlayingAtMs < 3500L)
            wasPlayingBeforePip = shouldResume
            if (!wasInPip) {
                userPausedInPip = false
                pipRecoveryAttempts = 0
                pipAutoResumedSinceEntry = 0
            }

            // Demote non-media sessions and keep ONLY the PiP session alive
            for (managed in sessions.values) {
                val s = managed.session ?: continue
                if (s !== session && s.isOpen) {
                    try {
                        s.settings.suspendMediaWhenInactive = true
                        s.setActive(false)
                        s.setFocused(false)
                        s.setPriorityHint(GeckoSession.PRIORITY_DEFAULT)
                    } catch (_: Exception) {}
                }
            }
            if (session != null) {
                // Ensure the playing media session is attached to the visible primary PiP GeckoView
                if (geckoViews["primary"]?.session !== session && session.isOpen) {
                    attachSessionToSlot("primary", session)
                }
                setSessionMediaKeepAlive(session, true)
                try {
                    session.setActive(true)
                    session.setPriorityHint(GeckoSession.PRIORITY_HIGH)
                } catch (_: Exception) {}
            }
            if (shouldResume && !userPausedInPip && !audioFocusLostBySystem) {
                requestMediaAudioFocus(force = false)
                if (!isMediaPlaying) {
                    schedulePipPlaybackRecovery(200L)
                }
            }
        } else {
            userPausedInPip = false
            wasPlayingBeforePip = false
            pipRecoveryAttempts = 0
            pipAutoResumedSinceEntry = 0
            if (session != null) {
                try {
                    if (isActivityStarted) {
                        if (!isMediaPlaying || (!backgroundPlayEnabled && !autoPipEnabled)) {
                            setSessionMediaKeepAlive(session, false)
                        }
                        // Restore active tab to primary view if PiP temporarily showed a background media session
                        val curPrimary = activeTabId?.let { sessions[it]?.session }
                        if (curPrimary != null && curPrimary !== session && curPrimary.isOpen) {
                            attachSessionToSlot("primary", curPrimary)
                        } else {
                            session.setActive(true)
                            session.setFocused(true)
                            session.setPriorityHint(GeckoSession.PRIORITY_HIGH)
                        }
                    } else {
                        // PiP was dismissed while app is backgrounded
                        if (!backgroundPlayEnabled || !isMediaPlaying) {
                            setSessionMediaKeepAlive(session, false)
                            session.setActive(false)
                            session.setPriorityHint(GeckoSession.PRIORITY_DEFAULT)
                        }
                    }
                } catch (_: Exception) {}
            }
        }
    }

    fun handleMediaControl(cmd: String) {
        val ms = activeMediaSession
        val session = activeMediaGeckoSession ?: activeTabId?.let { sessions[it]?.session }
        val activeUrl = (activeMediaTabId?.let { sessions[it]?.lastUrl }
            ?: activeTabId?.let { sessions[it]?.lastUrl }
            ?: "")
        val isYouTube = activeUrl.contains("youtube.com", ignoreCase = true) ||
            activeUrl.contains("youtu.be", ignoreCase = true)

        when (cmd) {
            "togglePlayPause" -> {
                if (isMediaPlaying) {
                    pipPauseCommandAtMs = System.currentTimeMillis()
                    userPausedInPip = true
                    cancelPipPlaybackRecovery()
                    if (isYouTube) postYoutubeCmd("pause")
                    ms?.pause()
                } else {
                    pipPauseCommandAtMs = 0L
                    userPausedInPip = false
                    audioFocusLostBySystem = false
                    pipRecoveryAttempts = 0
                    pipAutoResumedSinceEntry = 0
                    if (isInPipMode || backgroundPlayEnabled || autoPipEnabled) {
                        setSessionMediaKeepAlive(session, true)
                    }
                    requestMediaAudioFocus(force = false)
                    if (ms != null) {
                        ms.play()
                    } else if (isYouTube) {
                        postYoutubeCmd("play")
                    }
                }
            }
            "play" -> {
                pipPauseCommandAtMs = 0L
                userPausedInPip = false
                audioFocusLostBySystem = false
                pipRecoveryAttempts = 0
                pipAutoResumedSinceEntry = 0
                if (isInPipMode || backgroundPlayEnabled || autoPipEnabled) {
                    setSessionMediaKeepAlive(session, true)
                }
                requestMediaAudioFocus(force = false)
                if (ms != null) {
                    ms.play()
                } else if (isYouTube) {
                    postYoutubeCmd("play")
                }
            }
            "pause" -> {
                pipPauseCommandAtMs = System.currentTimeMillis()
                userPausedInPip = true
                cancelPipPlaybackRecovery()
                if (isYouTube) postYoutubeCmd("pause")
                ms?.pause()
            }
            "idleCleanup" -> {
                if (!isMediaPlaying && !isInPipMode) {
                    setSessionMediaKeepAlive(activeMediaGeckoSession, false)
                    abandonMediaAudioFocus()
                }
            }
            "toggleMute" -> {
                val nextMuted = !isMediaMuted
                isMediaMuted = nextMuted
                ms?.muteAudio(nextMuted)
                emitEvent(
                    mapOf(
                        "type" to "mediaState",
                        "playing" to isMediaPlaying,
                        "muted" to isMediaMuted,
                        "title" to mediaTitle,
                        "artist" to mediaArtist,
                        "tabId" to (activeMediaTabId ?: "")
                    )
                )
            }
            "seekBack" -> {
                if (isYouTube && coreExtensionPort != null) {
                    postYoutubeCmd("seekBy", seconds = -10)
                } else {
                    ms?.seekBackward()
                }
            }
            "seekForward" -> {
                if (isYouTube && coreExtensionPort != null) {
                    postYoutubeCmd("seekBy", seconds = 10)
                } else {
                    ms?.seekForward()
                }
            }
            "stop" -> {
                pipPauseCommandAtMs = System.currentTimeMillis()
                userPausedInPip = true
                cancelPipPlaybackRecovery()
                if (isYouTube) postYoutubeCmd("pause")
                ms?.pause()
                setSessionMediaKeepAlive(activeMediaGeckoSession, false)
                isMediaPlaying = false
                isMediaMuted = false
                abandonMediaAudioFocus()
                MediaPlaybackService.stopService(appContext)
                pipHost?.updateAutoPip(false, videoAspectWidth, videoAspectHeight)
                emitEvent(mapOf("type" to "mediaState", "playing" to false, "muted" to false, "title" to ""))
            }
        }
    }

    fun setInitialIntentUrl(url: String?) {
        if (!url.isNullOrBlank()) {
            initialIntentUrl = url
        }
    }

    fun notifyExternalIntentUrl(url: String) {
        emitEvent(mapOf("type" to "externalIntentUrl", "url" to url))
    }

    fun setEventSink(sink: EventChannel.EventSink?) {
        eventSink = sink
    }

    fun attachGeckoView(slot: String, view: GeckoView) {
        runOnMain {
            if (isDisposed) return@runOnMain
            // Release any previous GeckoView occupying this slot BEFORE reassigning
            // so GeckoDisplay never throws IllegalStateException on PiP/Split transitions.
            val prevView = geckoViews[slot]
            if (prevView != null && prevView !== view) {
                prevView.releaseSession()
            }
            view.setBackgroundColor(viewportBgColor)
            // Only coverUntilFirstPaint on fresh view attach — never blank an already-painted view!
            if (prevView !== view) {
                view.coverUntilFirstPaint(viewportBgColor)
            }
            geckoViews[slot] = view
            if (slot == "primary" || slot == "secondary") {
                view.visibility = if (isViewportVisible) View.VISIBLE else View.INVISIBLE
            }
            when (slot) {
                "primary" -> activeTabId?.let { id ->
                    sessions[id]?.session?.let { s -> attachSessionToSlot("primary", s) }
                }
                "secondary" -> splitTabId?.let { id ->
                    sessions[id]?.session?.let { s -> attachSessionToSlot("secondary", s) }
                }
                "glance" -> glanceSession?.session?.let { s ->
                    attachSessionToSlot("glance", s)
                }
            }
        }
    }

    fun detachGeckoView(slot: String, view: GeckoView) {
        runOnMain {
            if (geckoViews[slot] === view) {
                view.releaseSession()
                geckoViews.remove(slot)
            }
        }
    }

    private fun attachSessionToSlot(slot: String, session: GeckoSession) {
        val view = geckoViews[slot] ?: return
        if (slot == "primary" && activePopupSession != null && activePopupSession !== session) {
            val oldPopup = activePopupSession
            activePopupSession = null
            try {
                if (oldPopup != null && oldPopup.isOpen) oldPopup.close()
            } catch (_: Exception) {}
        }
        if (view.session === session) return
        for ((otherSlot, otherView) in geckoViews) {
            if (otherSlot != slot && otherView.session === session) {
                otherView.releaseSession()
            }
        }
        view.releaseSession()
        view.setSession(session)
        session.setActive(true)
        session.setFocused(slot == "primary" || slot == "glance")
        session.setPriorityHint(GeckoSession.PRIORITY_HIGH)
        if (slot == "primary") {
            runtimeInstance?.webExtensionController?.setTabActive(session, true)
        }
    }

    private inline fun runOnMain(crossinline block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            block()
        } else {
            mainHandler.post { block() }
        }
    }

    private fun emitEvent(payload: Map<String, Any?>) {
        if (isDisposed) return
        if (Looper.myLooper() == Looper.getMainLooper()) {
            try {
                eventSink?.success(payload)
            } catch (e: Exception) {
                Log.w(TAG, "emitEvent failed: ${e.message}")
            }
        } else {
            mainHandler.post {
                if (isDisposed) return@post
                try {
                    eventSink?.success(payload)
                } catch (e: Exception) {
                    Log.w(TAG, "emitEvent failed: ${e.message}")
                }
            }
        }
    }

    // --- Built-in First-Party Extension (uBlock-class Blocker, Zapper, Boosts, Force Dark, Reader) ---

    private fun installCoreBuiltInExtension(rt: GeckoRuntime) {
        rt.webExtensionController
            .ensureBuiltIn(CORE_EXT_URI, CORE_EXT_ID)
            .accept(
                { ext ->
                    if (ext != null && !isDisposed) {
                        ext.setMessageDelegate(
                            object : WebExtension.MessageDelegate {
                                override fun onConnect(port: WebExtension.Port) {
                                    coreExtensionPort = port
                                    coreConfigSentOnPort = false
                                    port.setDelegate(object : WebExtension.PortDelegate {
                                        override fun onPortMessage(
                                            message: Any,
                                            port: WebExtension.Port
                                        ) {
                                            handleCoreExtensionMessage(message)
                                        }

                                        override fun onDisconnect(port: WebExtension.Port) {
                                            if (coreExtensionPort === port) {
                                                coreExtensionPort = null
                                                coreConfigSentOnPort = false
                                            }
                                        }
                                    })
                                    latestCoreConfig?.let { cfg ->
                                        try {
                                            port.postMessage(cfg)
                                            coreConfigSentOnPort = true
                                        } catch (_: Exception) {}
                                    }
                                    if (isInPipMode || preparingForPip) {
                                        postPipModeToExtension(active = true, preparing = !isInPipMode)
                                    }
                                }
                            },
                            "aetherCore"
                        )
                    }
                },
                { err ->
                    Log.e(TAG, "Failed to install Aether Core built-in extension", err)
                }
            )
    }

    private fun handleCoreExtensionMessage(message: Any) {
        if (message !is JSONObject) return
        when (message.optString("type")) {
            "ready" -> {
                // Only push latestCoreConfig if onConnect didn't already send it (avoids 2x startup push)
                if (!coreConfigSentOnPort) {
                    latestCoreConfig?.let { cfg ->
                        try {
                            coreExtensionPort?.postMessage(cfg)
                            coreConfigSentOnPort = true
                        } catch (_: Exception) {}
                    }
                }
            }
            "adBlocked" -> {
                val blockedHost = message.optString("host")
                if (blockedHost.isNotEmpty()) {
                    recordBlockedContent(activeTabId ?: "", blockedHost, 1)
                }
            }
            "adBlockedBatch" -> {
                val count = message.optInt("count", 0)
                val hostsArr = message.optJSONArray("hosts")
                val hosts = ArrayList<String>()
                if (hostsArr != null) {
                    for (i in 0 until hostsArr.length()) {
                        val h = hostsArr.optString(i)
                        if (h.isNotEmpty()) hosts.add(h)
                    }
                }
                val effectiveCount = if (count > 0) count else hosts.size
                if (effectiveCount > 0) {
                    recordBlockedBatch(activeTabId ?: "", effectiveCount, hosts)
                }
            }
            "elementZapped" -> {
                emitEvent(
                    mapOf(
                        "type" to "elementZapped",
                        "host" to message.optString("host"),
                        "selector" to message.optString("selector")
                    )
                )
            }
            "zapperState" -> {
                emitEvent(
                    mapOf(
                        "type" to "zapperState",
                        "active" to message.optBoolean("active", false)
                    )
                )
            }
            "pageMeta" -> {
                emitEvent(
                    mapOf(
                        "type" to "pageMeta",
                        "url" to message.optString("url"),
                        "faviconUrl" to message.optString("faviconUrl"),
                        "themeColor" to message.optString("themeColor")
                    )
                )
            }
            "readerState" -> {
                emitEvent(
                    mapOf(
                        "type" to "readerState",
                        "active" to message.optBoolean("active", false)
                    )
                )
            }
        }
    }

    private fun extractHost(hostOrUri: String): String {
        val trimmed = hostOrUri.trim()
        if (trimmed.isEmpty()) return ""
        val schemeIdx = trimmed.indexOf("://")
        val rawHost = if (schemeIdx >= 0) {
            val start = schemeIdx + 3
            val slash = trimmed.indexOf('/', start)
            val end = if (slash >= 0) slash else trimmed.length
            val hostPort = trimmed.substring(start, end)
            val colon = hostPort.indexOf(':')
            if (colon >= 0) hostPort.substring(0, colon) else hostPort
        } else {
            trimmed
        }
        return rawHost.lowercase().removePrefix("www.")
    }

    private fun recordBlockedContent(tabId: String, hostOrUri: String, count: Int = 1) {
        if (isDisposed || tabId.isEmpty() || count <= 0) return
        runOnMain {
            val batch = blockedBatches.getOrPut(tabId) { BlockedBatch() }
            batch.count += count
            val host = extractHost(hostOrUri)
            if (host.isNotEmpty() && batch.hosts.size < 30) {
                batch.hosts.add(host)
            }
            scheduleBlockedFlush()
        }
    }

    private fun recordBlockedBatch(tabId: String, count: Int, hosts: List<String>) {
        if (isDisposed || tabId.isEmpty() || count <= 0) return
        runOnMain {
            val batch = blockedBatches.getOrPut(tabId) { BlockedBatch() }
            batch.count += count
            for (h in hosts) {
                if (batch.hosts.size >= 30) break
                val clean = extractHost(h)
                if (clean.isNotEmpty()) batch.hosts.add(clean)
            }
            scheduleBlockedFlush()
        }
    }

    private fun scheduleBlockedFlush() {
        if (!blockedFlushScheduled && !isDisposed) {
            blockedFlushScheduled = true
            mainHandler.postDelayed(blockedFlushRunnable, BLOCKED_BATCH_INTERVAL_MS)
        }
    }

    private fun flushBlockedBatchForTab(tabId: String) {
        val batch = blockedBatches.remove(tabId) ?: return
        if (batch.count > 0) {
            emitEvent(
                mapOf(
                    "type" to "contentBlockedBatch",
                    "tabId" to tabId,
                    "count" to batch.count,
                    "hosts" to ArrayList(batch.hosts)
                )
            )
        }
        if (blockedBatches.isEmpty() && blockedFlushScheduled) {
            blockedFlushScheduled = false
            mainHandler.removeCallbacks(blockedFlushRunnable)
        }
    }

    private fun flushAllBlockedBatches() {
        blockedFlushScheduled = false
        if (blockedBatches.isEmpty() || isDisposed) return
        val snapshot = ArrayList(blockedBatches.entries)
        blockedBatches.clear()
        for ((tabId, batch) in snapshot) {
            if (batch.count <= 0) continue
            emitEvent(
                mapOf(
                    "type" to "contentBlockedBatch",
                    "tabId" to tabId,
                    "count" to batch.count,
                    "hosts" to ArrayList(batch.hosts)
                )
            )
        }
    }

    // --- Real Firefox WebExtensions Controller ---

    private fun setupExtensionController(rt: GeckoRuntime) {
        val controller = rt.webExtensionController
        controller.setPromptDelegate(object : WebExtensionController.PromptDelegate {
            override fun onInstallPromptRequest(
                extension: WebExtension,
                permissions: Array<out String>,
                origins: Array<out String>,
                dataCollectionPermissions: Array<out String>
            ): GeckoResult<WebExtension.PermissionPromptResponse> {
                val result = GeckoResult<WebExtension.PermissionPromptResponse>()
                val requestId = UUID.randomUUID().toString()
                pendingInstallPrompts[requestId] = result

                val allPerms = ArrayList<String>()
                allPerms.addAll(permissions.toList())
                allPerms.addAll(origins.toList())
                allPerms.addAll(dataCollectionPermissions.toList())

                emitEvent(
                    mapOf(
                        "type" to "extensionInstallPrompt",
                        "requestId" to requestId,
                        "name" to (extension.metaData.name ?: extension.id),
                        "version" to extension.metaData.version,
                        "permissions" to allPerms
                    )
                )
                return result
            }

            override fun onUpdatePrompt(
                extension: WebExtension,
                newPermissions: Array<out String>,
                newOrigins: Array<out String>,
                newDataCollectionPermissions: Array<out String>
            ): GeckoResult<AllowOrDeny> {
                return GeckoResult.fromValue(AllowOrDeny.ALLOW)
            }
        })

        controller.setAddonManagerDelegate(object : WebExtensionController.AddonManagerDelegate {
            override fun onInstalled(extension: WebExtension) {
                registerExtensionDelegates(extension)
                emitEvent(mapOf("type" to "extensionsChanged"))
            }

            override fun onUninstalled(extension: WebExtension) {
                extensionCache.remove(extension.id)
                extensionActions.remove(extension.id)
                emitEvent(mapOf("type" to "extensionsChanged"))
            }

            override fun onEnabled(extension: WebExtension) {
                registerExtensionDelegates(extension)
                emitEvent(mapOf("type" to "extensionsChanged"))
            }

            override fun onDisabled(extension: WebExtension) {
                extensionCache[extension.id] = extension
                emitEvent(mapOf("type" to "extensionsChanged"))
            }
        })
    }

    private fun closeExtensionPopupSession() {
        val popup = activePopupSession ?: return
        activePopupSession = null
        val primaryView = geckoViews["primary"]
        if (primaryView != null && primaryView.session === popup) {
            primaryView.releaseSession()
            if (!isDisposed) {
                activeTabId?.let { id ->
                    sessions[id]?.session?.let { s ->
                        if (s.isOpen) attachSessionToSlot("primary", s)
                    }
                }
            }
        }
        try {
            if (popup.isOpen) popup.close()
        } catch (_: Exception) {}
        if (!isDisposed) {
            emitEvent(mapOf("type" to "extensionPopupState", "open" to false))
        }
    }

    private fun registerExtensionDelegates(ext: WebExtension) {
        if (ext.isBuiltIn || ext.id == CORE_EXT_ID) return
        extensionCache[ext.id] = ext
        ext.setActionDelegate(object : WebExtension.ActionDelegate {
            override fun onBrowserAction(
                extension: WebExtension,
                session: GeckoSession?,
                action: WebExtension.Action
            ) {
                extensionActions[extension.id] = action
            }

            override fun onPageAction(
                extension: WebExtension,
                session: GeckoSession?,
                action: WebExtension.Action
            ) {
                extensionActions[extension.id] = action
            }

            override fun onOpenPopup(
                extension: WebExtension,
                action: WebExtension.Action
            ): GeckoResult<GeckoSession> {
                closeExtensionPopupSession()
                val rt = ensureRuntimeInitialized()
                val popupSession = GeckoSession()
                popupSession.contentDelegate = object : GeckoSession.ContentDelegate {
                    override fun onCloseRequest(session: GeckoSession) {
                        if (activePopupSession === session) {
                            closeExtensionPopupSession()
                        } else {
                            try {
                                if (session.isOpen) session.close()
                            } catch (_: Exception) {}
                        }
                    }
                }
                popupSession.open(rt)
                activePopupSession = popupSession
                attachSessionToSlot("primary", popupSession)
                emitEvent(mapOf("type" to "extensionPopupState", "open" to true))
                return GeckoResult.fromValue(popupSession)
            }

            override fun onTogglePopup(
                extension: WebExtension,
                action: WebExtension.Action
            ): GeckoResult<GeckoSession> {
                if (activePopupSession != null) {
                    closeExtensionPopupSession()
                    return GeckoResult.fromValue(null)
                }
                return onOpenPopup(extension, action)
            }
        })
    }

    // --- Config Helpers (shared by individual and batched bootstrap IPCs) ---

    private fun toJsonValue(value: Any?): Any? {
        return when (value) {
            null -> JSONObject.NULL
            is JSONObject, is JSONArray, is String, is Number, is Boolean -> value
            is Map<*, *> -> {
                val obj = JSONObject()
                for ((k, v) in value) {
                    if (k != null) {
                        obj.put(k.toString(), toJsonValue(v))
                    }
                }
                obj
            }
            is Collection<*> -> {
                val arr = JSONArray()
                for (item in value) {
                    arr.put(toJsonValue(item))
                }
                arr
            }
            else -> value.toString()
        }
    }

    private fun buildCoreConfigJson(map: Map<*, *>): JSONObject {
        return JSONObject().apply {
            put("type", "updateConfig")
            put("adBlockEnabled", (map["adBlockEnabled"] as? Boolean) ?: true)
            put("cosmeticAdBlock", (map["cosmeticAdBlock"] as? Boolean) ?: true)
            put("forceDarkGlobal", (map["forceDarkGlobal"] as? Boolean) ?: false)
            put("youtubeAppMode", (map["youtubeAppMode"] as? Boolean) ?: true)
            put("youtubeBackgroundPlay", (map["youtubeBackgroundPlay"] as? Boolean) ?: true)

            val allowlist = (map["allowlistedHosts"] as? List<*>)?.mapNotNull { it?.toString() } ?: emptyList()
            put("allowlistedHosts", JSONArray(allowlist))

            val customRules = (map["customFilterRules"] as? List<*>)?.mapNotNull { it?.toString() } ?: emptyList()
            put("customFilterRules", JSONArray(customRules))

            val siteMap = (map["forceDarkSites"] as? Map<*, *>) ?: emptyMap<Any?, Any?>()
            val siteJson = JSONObject()
            for ((k, v) in siteMap) {
                if (k != null) siteJson.put(k.toString(), v == true)
            }
            put("forceDarkSites", siteJson)

            val zappedMap = (map["zappedSelectors"] as? Map<*, *>) ?: emptyMap<Any?, Any?>()
            val zappedJson = JSONObject()
            for ((k, v) in zappedMap) {
                if (k != null) {
                    val list = (v as? List<*>)?.mapNotNull { it?.toString() } ?: emptyList()
                    zappedJson.put(k.toString(), JSONArray(list))
                }
            }
            put("zappedSelectors", zappedJson)

            val boostsMap = (map["boosts"] as? Map<*, *>) ?: emptyMap<Any?, Any?>()
            val boostsJson = JSONObject()
            for ((host, cfg) in boostsMap) {
                if (host != null && cfg is Map<*, *>) {
                    boostsJson.put(host.toString(), toJsonValue(cfg))
                }
            }
            put("boosts", boostsJson)

            val scripts = (map["userscripts"] as? List<*>) ?: emptyList<Any?>()
            val scriptsArr = JSONArray()
            for (s in scripts) {
                if (s is Map<*, *>) {
                    scriptsArr.put(toJsonValue(s))
                }
            }
            put("userscripts", scriptsArr)
        }
    }

    private fun applyCoreExtensionConfigMap(map: Map<*, *>) {
        val json = buildCoreConfigJson(map)
        latestCoreConfig = json
        coreExtensionPort?.let { port ->
            try {
                port.postMessage(json)
                coreConfigSentOnPort = true
            } catch (_: Exception) {}
        }
    }

    private fun applyCoreExtensionDelta(op: String, dataMap: Map<*, *>) {
        if (op.isEmpty()) return
        val cfg = latestCoreConfig ?: JSONObject().apply {
            put("type", "updateConfig")
            put("adBlockEnabled", true)
            put("cosmeticAdBlock", true)
            put("forceDarkGlobal", false)
            put("youtubeAppMode", true)
            put("youtubeBackgroundPlay", true)
            put("allowlistedHosts", JSONArray())
            put("customFilterRules", JSONArray())
            put("forceDarkSites", JSONObject())
            put("zappedSelectors", JSONObject())
            put("boosts", JSONObject())
            put("userscripts", JSONArray())
        }.also { latestCoreConfig = it }

        when (op) {
            "setForceDarkSite" -> {
                val host = dataMap["host"]?.toString()?.trim().orEmpty()
                val enabledObj = dataMap["enabled"]
                if (host.isNotEmpty()) {
                    val sites = cfg.optJSONObject("forceDarkSites") ?: JSONObject().also {
                        cfg.put("forceDarkSites", it)
                    }
                    if (enabledObj == null) {
                        sites.remove(host)
                    } else {
                        sites.put(host, enabledObj == true)
                    }
                }
            }
            "setSiteBoost" -> {
                val host = dataMap["host"]?.toString()?.trim().orEmpty()
                if (host.isNotEmpty()) {
                    val boosts = cfg.optJSONObject("boosts") ?: JSONObject().also {
                        cfg.put("boosts", it)
                    }
                    val boostVal = dataMap["boost"]
                    if (boostVal is Map<*, *>) {
                        boosts.put(host, toJsonValue(boostVal))
                    } else {
                        boosts.remove(host)
                    }
                }
            }
            "addZappedSelector" -> {
                val host = dataMap["host"]?.toString()?.trim().orEmpty()
                val selector = dataMap["selector"]?.toString()?.trim().orEmpty()
                if (host.isNotEmpty() && selector.isNotEmpty()) {
                    val zapped = cfg.optJSONObject("zappedSelectors") ?: JSONObject().also {
                        cfg.put("zappedSelectors", it)
                    }
                    val arr = zapped.optJSONArray(host) ?: JSONArray().also { zapped.put(host, it) }
                    var exists = false
                    for (i in 0 until arr.length()) {
                        if (arr.optString(i) == selector) {
                            exists = true
                            break
                        }
                    }
                    if (!exists) arr.put(selector)
                }
            }
            "clearZappedHost" -> {
                val host = dataMap["host"]?.toString()?.trim().orEmpty()
                if (host.isNotEmpty()) {
                    cfg.optJSONObject("zappedSelectors")?.remove(host)
                }
            }
            "setAllowlistedHosts" -> {
                val list = (dataMap["allowlistedHosts"] as? List<*>)?.mapNotNull { it?.toString() } ?: emptyList()
                cfg.put("allowlistedHosts", JSONArray(list))
            }
            "setFilterRules" -> {
                val list = (dataMap["customFilterRules"] as? List<*>)?.mapNotNull { it?.toString() } ?: emptyList()
                cfg.put("customFilterRules", JSONArray(list))
            }
            "setUserscripts" -> {
                val list = (dataMap["userscripts"] as? List<*>) ?: emptyList<Any?>()
                val arr = JSONArray()
                for (item in list) {
                    if (item is Map<*, *>) arr.put(toJsonValue(item))
                }
                cfg.put("userscripts", arr)
            }
        }

        val dataJson = (toJsonValue(dataMap) as? JSONObject) ?: JSONObject()
        val deltaMsg = JSONObject().apply {
            put("type", "configDelta")
            put("op", op)
            put("data", dataJson)
        }
        coreExtensionPort?.let { port ->
            try {
                port.postMessage(deltaMsg)
            } catch (_: Exception) {}
        }
    }

    private fun applyPrivacySettings(
        etpLevel: String,
        httpsOnly: Boolean,
        colorScheme: String?,
        darkPreferred: Boolean
    ) {
        val rt = runtimeInstance
        if (rt == null) {
            pendingPrivacySettings = PendingPrivacySettings(etpLevel, httpsOnly, colorScheme, darkPreferred)
            return
        }
        applyPrivacySettingsToRuntime(rt, etpLevel, httpsOnly, colorScheme, darkPreferred)
    }

    private fun applyPrivacySettingsToRuntime(
        rt: GeckoRuntime,
        etpLevel: String,
        httpsOnly: Boolean,
        colorScheme: String?,
        darkPreferred: Boolean
    ) {
        val cb = rt.settings.contentBlocking
        when (etpLevel) {
            "strict" -> {
                cb.setEnhancedTrackingProtectionLevel(ContentBlocking.EtpLevel.STRICT)
                cb.setAntiTracking(ContentBlocking.AntiTracking.STRICT)
            }
            "standard" -> {
                cb.setEnhancedTrackingProtectionLevel(ContentBlocking.EtpLevel.DEFAULT)
                cb.setAntiTracking(ContentBlocking.AntiTracking.DEFAULT)
            }
            else -> {
                cb.setEnhancedTrackingProtectionLevel(ContentBlocking.EtpLevel.NONE)
                cb.setAntiTracking(ContentBlocking.AntiTracking.NONE)
            }
        }
        rt.settings.allowInsecureConnections =
            if (httpsOnly) GeckoRuntimeSettings.HTTPS_ONLY
            else GeckoRuntimeSettings.ALLOW_ALL
        rt.settings.preferredColorScheme = when (colorScheme) {
            "light" -> GeckoRuntimeSettings.COLOR_SCHEME_LIGHT
            "dark", "oled" -> GeckoRuntimeSettings.COLOR_SCHEME_DARK
            "system" -> GeckoRuntimeSettings.COLOR_SCHEME_SYSTEM
            else -> if (darkPreferred) GeckoRuntimeSettings.COLOR_SCHEME_DARK
            else GeckoRuntimeSettings.COLOR_SCHEME_LIGHT
        }
    }

    private fun applyDohConfig(mode: String, customUrl: String? = null) {
        val (_, uri) = resolveDohConfig(mode, customUrl)
        // Persist immediately so next cold start configures TRR in GeckoRuntimeSettings.Builder
        try {
            appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putString(PREF_DOH_MODE, mode)
                .putString(PREF_DOH_URI, uri)
                .apply()
        } catch (_: Exception) {}

        val rt = runtimeInstance
        if (rt == null) {
            pendingDohConfig = mode to customUrl
            return
        }
        applyDohToRuntime(rt, mode, customUrl)
    }

    private fun applyDohToRuntime(rt: GeckoRuntime, mode: String, customUrl: String?) {
        val (trrMode, uri) = resolveDohConfig(mode, customUrl)
        try {
            rt.settings.setTrustedRecursiveResolverMode(trrMode)
            if (uri.isNotEmpty()) {
                rt.settings.setTrustedRecursiveResolverUri(uri)
            }
        } catch (e: Exception) {
            Log.w(TAG, "setDohConfig failed: ${e.message}")
        }
    }

    private fun applyMediaOptions(backgroundPlay: Boolean, autoPip: Boolean) {
        backgroundPlayEnabled = backgroundPlay
        autoPipEnabled = autoPip
        // Never disable suspendMediaWhenInactive globally on all sessions:
        // keep it true on idle background tabs, and false ONLY on active playing / PiP session.
        val activeMedia = activeMediaGeckoSession
        sessions.values.forEach { managed ->
            val s = managed.session ?: return@forEach
            val keepAlive = s === activeMedia && (isInPipMode || (isMediaPlaying && (backgroundPlayEnabled || autoPipEnabled)))
            setSessionMediaKeepAlive(s, keepAlive)
        }
        if (!backgroundPlayEnabled) {
            MediaPlaybackService.stopService(appContext)
        }
        pipHost?.updateAutoPip(shouldAutoEnterPip(), videoAspectWidth, videoAspectHeight)
    }

    private fun applyViewportBackgroundColor(color: Int) {
        viewportBgColor = color
        runOnMain {
            geckoViews.values.forEach { view ->
                view.setBackgroundColor(color)
                // Do NOT call coverUntilFirstPaint(color) on already-painted views (it blanks content!)
                try {
                    view.session?.compositorController?.setClearColor(color)
                } catch (_: Exception) {}
            }
        }
    }

    private fun setAutoHideChromeEnabled(enabled: Boolean) {
        autoHideChromeEnabled = enabled
        scrollDeltaAccum = 0f
        if (!enabled && chromeHidden) {
            chromeHidden = false
            emitEvent(mapOf("type" to "chromeVisibility", "hidden" to false))
        }
    }

    private fun resetChromeVisibility(tabId: String) {
        if (tabId == activeTabId) {
            scrollDeltaAccum = 0f
            if (chromeHidden) {
                chromeHidden = false
                emitEvent(mapOf("type" to "chromeVisibility", "hidden" to false))
            }
        }
    }

    // --- MethodChannel Dispatcher ---

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getStorageDirectory" -> {
                // Runtime-free so Dart can load boot.json before GeckoRuntime initializes!
                result.success(appContext.filesDir.absolutePath)
            }

            "getInitialIntentUrl" -> {
                val url = initialIntentUrl
                initialIntentUrl = null
                result.success(url)
            }

            "bootstrapEngineConfig" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<Any?, Any?>()
                val etp = (args["etpLevel"] as? String)
                    ?: (args["antiTracking"] as? String)
                    ?: "strict"
                val httpsOnly = (args["httpsOnly"] as? Boolean) ?: true
                val colorScheme = args["colorScheme"] as? String
                val darkPreferred = (args["darkPreferred"] as? Boolean) ?: (colorScheme != "light")
                applyPrivacySettings(etp, httpsOnly, colorScheme, darkPreferred)

                val dohMode = (args["dohMode"] as? String) ?: "cloudflare"
                val dohUrl = (args["dohUrl"] as? String) ?: (args["url"] as? String)
                applyDohConfig(dohMode, dohUrl)

                (args["viewportBgColor"] as? Number)?.toInt()?.let { color ->
                    applyViewportBackgroundColor(color)
                }

                val bgPlay = (args["backgroundPlay"] as? Boolean)
                    ?: (args["backgroundPlayEnabled"] as? Boolean)
                    ?: true
                val autoPip = (args["autoPip"] as? Boolean)
                    ?: (args["autoPipEnabled"] as? Boolean)
                    ?: true
                applyMediaOptions(bgPlay, autoPip)

                (args["autoHideChromeEnabled"] as? Boolean)?.let { enabled ->
                    setAutoHideChromeEnabled(enabled)
                }

                val coreCfg = args["coreConfig"] as? Map<*, *>
                if (coreCfg != null) {
                    applyCoreExtensionConfigMap(coreCfg)
                }
                result.success(null)
            }

            "setAutoHideChromeEnabled" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                setAutoHideChromeEnabled(enabled)
                result.success(null)
            }

            "closeTabs" -> {
                val tabIds = call.argument<List<String>>("tabIds") ?: emptyList()
                for (id in tabIds) {
                    closeTab(id)
                }
                result.success(null)
            }

            "sleepTabs" -> {
                val tabIds = call.argument<List<String>>("tabIds") ?: emptyList()
                for (id in tabIds) {
                    sleepTab(id)
                }
                result.success(null)
            }

            "updateCoreExtensionDelta" -> {
                val op = call.argument<String>("op") ?: ""
                val nestedData = call.argument<Map<String, Any?>>("data")
                val dataMap: Map<*, *> = nestedData ?: ((call.arguments as? Map<*, *>)?.filterKeys { it != "op" } ?: emptyMap<Any?, Any?>())
                applyCoreExtensionDelta(op, dataMap)
                result.success(null)
            }

            "switchTab" -> {
                val tabId = call.argument<String>("tabId") ?: return result.success(null)
                val url = call.argument<String>("url") ?: ""
                val isPrivate = call.argument<Boolean>("isPrivate") ?: false
                val desktopMode = call.argument<Boolean>("desktopMode") ?: false
                val contextId = call.argument<String>("contextId")
                val loadIfNew = call.argument<Boolean>("loadIfNew") ?: true
                val forceLoad = call.argument<Boolean>("forceLoad") ?: false
                switchTab(tabId, url, isPrivate, desktopMode, contextId, loadIfNew, forceLoad)
                result.success(null)
            }

            "enterPip" -> {
                val ok = pipHost?.enterPip(videoAspectWidth, videoAspectHeight) ?: false
                result.success(ok)
            }

            "setMediaOptions" -> {
                val bgPlay = call.argument<Boolean>("backgroundPlay") ?: true
                val autoPip = call.argument<Boolean>("autoPip") ?: true
                applyMediaOptions(bgPlay, autoPip)
                result.success(null)
            }

            "deactivatePrimary" -> {
                activeTabId?.let { id ->
                    sessions[id]?.session?.let { s ->
                        if (!(s === activeMediaGeckoSession && (isInPipMode || (isMediaPlaying && backgroundPlayEnabled)))) {
                            s.setActive(false)
                        }
                        s.setFocused(false)
                        s.setPriorityHint(GeckoSession.PRIORITY_DEFAULT)
                        runtimeInstance?.webExtensionController?.setTabActive(s, false)
                    }
                }
                geckoViews["primary"]?.releaseSession()
                result.success(null)
            }

            "exitFullScreen" -> {
                val tabId = call.argument<String>("tabId") ?: activeTabId
                try {
                    tabId?.let { sessions[it]?.session?.exitFullScreen() }
                } catch (_: Exception) {}
                result.success(null)
            }

            "setChromeHidden" -> {
                val hidden = call.argument<Boolean>("hidden") ?: false
                chromeHidden = hidden
                scrollDeltaAccum = 0f
                result.success(null)
            }

            "closeExtensionPopup" -> {
                closeExtensionPopupSession()
                result.success(null)
            }

            "setViewportBackgroundColor" -> {
                val color = (call.argument<Number>("color")?.toInt()) ?: viewportBgColor
                applyViewportBackgroundColor(color)
                result.success(null)
            }

            "youtubeCmd" -> {
                val cmd = call.argument<String>("cmd") ?: ""
                val value = call.argument<Any>("value")
                if (cmd.isNotEmpty()) {
                    postYoutubeCmd(cmd, value = value)
                }
                result.success(null)
            }

            "attachSplitTab" -> {
                val tabId = call.argument<String>("tabId") ?: return result.success(null)
                val url = call.argument<String>("url") ?: ""
                val isPrivate = call.argument<Boolean>("isPrivate") ?: false
                val desktopMode = call.argument<Boolean>("desktopMode") ?: false
                val contextId = call.argument<String>("contextId")
                attachSplitTab(tabId, url, isPrivate, desktopMode, contextId)
                result.success(null)
            }

            "detachSplit" -> {
                detachSplit()
                result.success(null)
            }

            "openGlance" -> {
                val url = call.argument<String>("url") ?: ""
                val isPrivate = call.argument<Boolean>("isPrivate") ?: false
                val contextId = call.argument<String>("contextId")
                if (url.isNotEmpty()) {
                    openGlance(url, isPrivate, contextId)
                }
                result.success(null)
            }

            "promoteGlance" -> {
                val newTabId = call.argument<String>("tabId") ?: ""
                if (newTabId.isNotEmpty()) {
                    promoteGlanceToTab(newTabId)
                }
                result.success(null)
            }

            "closeGlance" -> {
                closeGlance()
                result.success(null)
            }

            "loadUrl" -> {
                val tabId = call.argument<String>("tabId") ?: activeTabId
                val url = call.argument<String>("url") ?: ""
                if (tabId != null && url.isNotEmpty()) {
                    val managed = sessions[tabId]
                    if (managed?.session != null && managed.session!!.isOpen) {
                        if (tabId == activeTabId) {
                            attachSessionToSlot("primary", managed.session!!)
                        }
                        managed.lastUrl = url
                        managed.session?.loadUri(url)
                    } else {
                        switchTab(
                            tabId,
                            url,
                            managed?.isPrivate ?: false,
                            managed?.desktopMode ?: false,
                            managed?.contextId,
                            true,
                            true
                        )
                    }
                }
                result.success(null)
            }

            "goBack" -> {
                val tabId = call.argument<String>("tabId") ?: activeTabId
                if (tabId == "__glance__") {
                    glanceSession?.session?.goBack()
                } else {
                    sessions[tabId]?.session?.goBack()
                }
                result.success(null)
            }

            "goForward" -> {
                val tabId = call.argument<String>("tabId") ?: activeTabId
                sessions[tabId]?.session?.goForward()
                result.success(null)
            }

            "reload" -> {
                val tabId = call.argument<String>("tabId") ?: activeTabId
                val bypass = call.argument<Boolean>("bypassCache") ?: false
                val flags = if (bypass) GeckoSession.LOAD_FLAGS_BYPASS_CACHE else GeckoSession.LOAD_FLAGS_NONE
                sessions[tabId]?.session?.reload(flags)
                result.success(null)
            }

            "stop" -> {
                val tabId = call.argument<String>("tabId") ?: activeTabId
                sessions[tabId]?.session?.stop()
                result.success(null)
            }

            "setDesktopMode" -> {
                val tabId = call.argument<String>("tabId") ?: activeTabId
                // Accept both "enabled" and "desktopMode" keys for full compatibility
                val enabled = (call.argument<Boolean>("enabled")
                    ?: call.argument<Boolean>("desktopMode")) == true
                sessions[tabId]?.let { managed ->
                    managed.desktopMode = enabled
                    managed.session?.settings?.userAgentMode =
                        if (enabled) GeckoSessionSettings.USER_AGENT_MODE_DESKTOP
                        else GeckoSessionSettings.USER_AGENT_MODE_MOBILE
                    managed.session?.settings?.viewportMode =
                        if (enabled) GeckoSessionSettings.VIEWPORT_MODE_DESKTOP
                        else GeckoSessionSettings.VIEWPORT_MODE_MOBILE
                    managed.session?.reload()
                }
                result.success(null)
            }

            "sleepTab" -> {
                val tabId = call.argument<String>("tabId")
                if (tabId != null) sleepTab(tabId)
                result.success(null)
            }

            "closeTab" -> {
                val tabId = call.argument<String>("tabId")
                if (tabId != null) closeTab(tabId)
                result.success(null)
            }

            "setViewportVisible" -> {
                val visible = call.argument<Boolean>("visible") ?: true
                isViewportVisible = visible
                runOnMain {
                    val primaryVis = if (visible || isInPipMode) View.VISIBLE else View.INVISIBLE
                    val secondaryVis = if (visible) View.VISIBLE else View.INVISIBLE
                    geckoViews["primary"]?.visibility = primaryVis
                    geckoViews["secondary"]?.visibility = secondaryVis
                }
                result.success(null)
            }

            "findInPage" -> {
                val tabId = call.argument<String>("tabId") ?: activeTabId
                val query = call.argument<String>("query") ?: ""
                val backwards = call.argument<Boolean>("backwards") ?: false
                val flags = if (backwards) {
                    GeckoSession.FINDER_FIND_BACKWARDS
                } else {
                    GeckoSession.FINDER_FIND_FORWARD
                }
                sessions[tabId]?.session?.finder?.let { finder ->
                    finder.displayFlags = GeckoSession.FINDER_DISPLAY_HIGHLIGHT_ALL
                    finder.find(query, flags)
                }
                result.success(null)
            }

            "clearFind" -> {
                val tabId = call.argument<String>("tabId") ?: activeTabId
                sessions[tabId]?.session?.finder?.clear()
                result.success(null)
            }

            "updatePrivacySettings" -> {
                val etp = call.argument<String>("etpLevel") ?: "strict"
                val httpsOnly = call.argument<Boolean>("httpsOnly") ?: true
                val colorScheme = call.argument<String>("colorScheme")
                val darkPreferred = call.argument<Boolean>("darkPreferred") ?: true
                applyPrivacySettings(etp, httpsOnly, colorScheme, darkPreferred)
                result.success(null)
            }

            "clearBrowsingData" -> {
                val cache = call.argument<Boolean>("cache") ?: true
                val cookies = call.argument<Boolean>("cookies") ?: true
                val siteData = call.argument<Boolean>("siteData") ?: true
                var flags = 0L
                if (cache) flags = flags or StorageController.ClearFlags.ALL_CACHES
                if (cookies) flags = flags or StorageController.ClearFlags.COOKIES
                if (siteData) flags = flags or StorageController.ClearFlags.SITE_DATA
                if (flags != 0L) {
                    val rt = ensureRuntimeInitialized()
                    rt.storageController.clearData(flags).accept(
                        { result.success(null) },
                        { result.success(null) }
                    )
                } else {
                    result.success(null)
                }
            }

            "setDohConfig" -> {
                val mode = call.argument<String>("mode") ?: "cloudflare"
                val customUrl = call.argument<String>("dohUrl") ?: call.argument<String>("url")
                applyDohConfig(mode, customUrl)
                result.success(null)
            }

            "savePageAsPdf" -> {
                val tabId = call.argument<String>("tabId") ?: activeTabId
                val rawTitle = call.argument<String>("title") ?: "Aether_Page"
                val session = tabId?.let { sessions[it]?.session }
                if (session == null) {
                    result.success(mapOf("ok" to false, "error" to "No active page"))
                    return
                }
                val safeName = rawTitle
                    .replace("..", "_")
                    .replace(Regex("[^a-zA-Z0-9._\\- ]"), "_")
                    .trim(' ', '.', '_')
                    .take(64)
                    .ifBlank { "Aether_Page" } + ".pdf"
                session.saveAsPdf().accept(
                    { inputStream ->
                        if (inputStream == null) {
                            result.success(mapOf("ok" to false, "error" to "Empty PDF stream"))
                            return@accept
                        }
                        ioExecutor.execute {
                            try {
                                val savedUri: String
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                    val values = ContentValues().apply {
                                        put(MediaStore.Downloads.DISPLAY_NAME, safeName)
                                        put(MediaStore.Downloads.MIME_TYPE, "application/pdf")
                                        put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                                    }
                                    val resolver = appContext.contentResolver
                                    val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                                        ?: throw IllegalStateException("Could not create Download entry")
                                    val outStream = resolver.openOutputStream(uri)
                                        ?: throw IllegalStateException("Could not open Download output stream")
                                    outStream.use { out ->
                                        inputStream.use { inp -> inp.copyTo(out) }
                                    }
                                    savedUri = uri.toString()
                                } else {
                                    val dir = appContext.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
                                        ?: appContext.filesDir
                                    if (!dir.exists()) dir.mkdirs()
                                    val file = File(dir, safeName)
                                    FileOutputStream(file).use { out ->
                                        inputStream.use { inp -> inp.copyTo(out) }
                                    }
                                    savedUri = Uri.fromFile(file).toString()
                                }
                                mainHandler.post {
                                    result.success(
                                        mapOf(
                                            "ok" to true,
                                            "filename" to safeName,
                                            "uri" to savedUri,
                                            "filePath" to savedUri
                                        )
                                    )
                                }
                            } catch (e: Exception) {
                                try { inputStream.close() } catch (_: Exception) {}
                                Log.w(TAG, "savePageAsPdf write error: ${e.message}")
                                mainHandler.post {
                                    result.success(mapOf("ok" to false, "error" to (e.message ?: "Write error")))
                                }
                            }
                        }
                    },
                    { err ->
                        result.success(mapOf("ok" to false, "error" to (err?.message ?: "PDF failed")))
                    }
                )
            }

            "printPage" -> {
                val tabId = call.argument<String>("tabId") ?: activeTabId
                val managed = tabId?.let { sessions[it] }
                val session = managed?.session
                val host = pipHost
                if (session == null || host == null) {
                    result.success(false)
                    return
                }
                val jobTitle = call.argument<String>("title")?.ifBlank { null }
                    ?: managed.lastUrl.ifBlank { "Aether Page" }
                session.saveAsPdf().accept(
                    { inputStream ->
                        if (inputStream == null) {
                            result.success(false)
                            return@accept
                        }
                        val started = host.printPdfStream(jobTitle, inputStream)
                        result.success(started)
                    },
                    { err ->
                        Log.w(TAG, "printPage saveAsPdf failed: ${err?.message}")
                        result.success(false)
                    }
                )
            }

            "shareText" -> {
                val title = (call.argument<String>("title") ?: "").take(512)
                val text = (call.argument<String>("text") ?: "").take(32768)
                if (text.isNotBlank()) {
                    try {
                        val sendIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            if (title.isNotBlank()) putExtra(Intent.EXTRA_SUBJECT, title)
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        val chooser = Intent.createChooser(sendIntent, "Share via").apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        appContext.startActivity(chooser)
                    } catch (e: Exception) {
                        Log.w(TAG, "shareText failed: ${e.message}")
                    }
                }
                result.success(null)
            }

            "mediaControl" -> {
                val cmd = call.argument<String>("cmd") ?: ""
                if (cmd.isNotEmpty()) {
                    handleMediaControl(cmd)
                }
                result.success(null)
            }

            "syncCoreExtensionConfig" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<Any?, Any?>()
                applyCoreExtensionConfigMap(args)
                result.success(null)
            }

            "toggleReaderMode" -> {
                val theme = call.argument<String>("theme") ?: "dark"
                val fontSize = call.argument<Int>("fontSize") ?: 18
                val msg = JSONObject().apply {
                    put("type", "toggleReader")
                    put("theme", theme)
                    put("fontSize", fontSize)
                }
                coreExtensionPort?.postMessage(msg)
                result.success(null)
            }

            "toggleZapper" -> {
                val msg = JSONObject().apply { put("type", "toggleZapper") }
                coreExtensionPort?.postMessage(msg)
                result.success(null)
            }

            "evalJs" -> {
                val code = call.argument<String>("code") ?: ""
                if (code.isNotEmpty()) {
                    val msg = JSONObject().apply {
                        put("type", "evalJs")
                        put("code", code)
                    }
                    coreExtensionPort?.postMessage(msg)
                }
                result.success(null)
            }

            "listExtensions" -> {
                val rt = ensureRuntimeInitialized()
                rt.webExtensionController.list().accept(
                    { list ->
                        val items = ArrayList<Map<String, Any?>>()
                        list?.forEach { ext ->
                            registerExtensionDelegates(ext)
                            items.add(
                                mapOf(
                                    "id" to ext.id,
                                    "name" to (ext.metaData.name ?: ext.id),
                                    "version" to ext.metaData.version,
                                    "description" to (ext.metaData.description ?: ""),
                                    "enabled" to ext.metaData.enabled,
                                    "allowedInPrivate" to ext.metaData.allowedInPrivateBrowsing,
                                    "isBuiltIn" to (ext.isBuiltIn || ext.id == CORE_EXT_ID),
                                    "optionsPageUrl" to (ext.metaData.optionsPageUrl ?: ""),
                                    "hasAction" to extensionActions.containsKey(ext.id)
                                )
                            )
                        }
                        runOnMain { result.success(items) }
                    },
                    { err ->
                        Log.w(TAG, "listExtensions error: ${err?.message}")
                        runOnMain { result.success(emptyList<Map<String, Any?>>()) }
                    }
                )
            }

            "installExtension" -> {
                val url = (call.argument<String>("url") ?: "").trim()
                if (!url.startsWith("https://", ignoreCase = true)) {
                    result.success(mapOf("ok" to false, "error" to "Only HTTPS extension URLs are allowed"))
                    return
                }
                val rt = ensureRuntimeInitialized()
                rt.webExtensionController
                    .install(url, WebExtensionController.INSTALLATION_METHOD_MANAGER)
                    .accept(
                        { ext ->
                            if (ext != null) {
                                registerExtensionDelegates(ext)
                                runOnMain {
                                    result.success(
                                        mapOf(
                                            "ok" to true,
                                            "id" to ext.id,
                                            "name" to (ext.metaData.name ?: ext.id)
                                        )
                                    )
                                }
                            } else {
                                runOnMain {
                                    result.success(mapOf("ok" to false, "error" to "Install cancelled"))
                                }
                            }
                        },
                        { err ->
                            runOnMain {
                                result.success(
                                    mapOf(
                                        "ok" to false,
                                        "error" to (err?.message ?: "Failed to install extension")
                                    )
                                )
                            }
                        }
                    )
            }

            "setExtensionEnabled" -> {
                val id = call.argument<String>("id") ?: ""
                val enabled = call.argument<Boolean>("enabled") ?: true
                val ext = extensionCache[id] ?: return result.success(false)
                val rt = ensureRuntimeInitialized()
                val op = if (enabled) {
                    rt.webExtensionController.enable(ext, WebExtensionController.EnableSource.USER)
                } else {
                    rt.webExtensionController.disable(ext, WebExtensionController.EnableSource.USER)
                }
                op.accept(
                    { updated ->
                        if (updated != null) extensionCache[updated.id] = updated
                        runOnMain { result.success(true) }
                    },
                    { runOnMain { result.success(false) } }
                )
            }

            "setExtensionPrivateAllowed" -> {
                val id = call.argument<String>("id") ?: ""
                val allowed = call.argument<Boolean>("allowed") ?: false
                val ext = extensionCache[id] ?: return result.success(false)
                val rt = ensureRuntimeInitialized()
                rt.webExtensionController.setAllowedInPrivateBrowsing(ext, allowed).accept(
                    { updated ->
                        if (updated != null) extensionCache[updated.id] = updated
                        runOnMain { result.success(true) }
                    },
                    { runOnMain { result.success(false) } }
                )
            }

            "uninstallExtension" -> {
                val id = call.argument<String>("id") ?: ""
                val ext = extensionCache[id] ?: return result.success(false)
                val rt = ensureRuntimeInitialized()
                rt.webExtensionController.uninstall(ext).accept(
                    {
                        extensionCache.remove(id)
                        extensionActions.remove(id)
                        runOnMain { result.success(true) }
                    },
                    { runOnMain { result.success(false) } }
                )
            }

            "triggerExtensionAction" -> {
                val id = call.argument<String>("id") ?: ""
                extensionActions[id]?.click()
                result.success(null)
            }

            "respondInstallPrompt" -> {
                val reqId = call.argument<String>("requestId") ?: ""
                val allow = call.argument<Boolean>("allow") ?: false
                pendingInstallPrompts.remove(reqId)?.complete(
                    WebExtension.PermissionPromptResponse(allow, false, false)
                )
                result.success(null)
            }

            "respondJsPrompt" -> {
                val promptId = call.argument<String>("promptId") ?: ""
                val confirmed = call.argument<Boolean>("confirmed") ?: false
                val textValue = call.argument<String>("textValue")
                val choiceIndex = call.argument<Int>("choiceIndex")
                pendingJsPrompts.remove(promptId)?.let { (prompt, pendingResult) ->
                    val response = when (prompt) {
                        is GeckoSession.PromptDelegate.AlertPrompt -> prompt.dismiss()
                        is GeckoSession.PromptDelegate.ButtonPrompt -> {
                            if (confirmed) {
                                prompt.confirm(GeckoSession.PromptDelegate.ButtonPrompt.Type.POSITIVE)
                            } else {
                                prompt.dismiss()
                            }
                        }
                        is GeckoSession.PromptDelegate.TextPrompt -> {
                            if (confirmed) prompt.confirm(textValue ?: "") else prompt.dismiss()
                        }
                        is GeckoSession.PromptDelegate.ChoicePrompt -> {
                            if (confirmed && choiceIndex != null && choiceIndex in prompt.choices.indices) {
                                prompt.confirm(prompt.choices[choiceIndex])
                            } else {
                                prompt.dismiss()
                            }
                        }
                        else -> prompt.dismiss()
                    }
                    pendingResult.complete(response)
                }
                result.success(null)
            }

            "startDownload" -> {
                val url = call.argument<String>("url") ?: ""
                val filename = call.argument<String>("filename") ?: "download"
                val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                if (url.isNotEmpty()) {
                    enqueueSystemDownload(url, filename, mimeType)
                }
                result.success(null)
            }

            "openDownloadedFile" -> {
                val path = (call.argument<String>("filePath") ?: "").trim()
                val mimeType = (call.argument<String>("mimeType") ?: "*/*").ifBlank { "*/*" }
                if (path.isNotEmpty()) {
                    try {
                        val parsed = Uri.parse(path)
                        if (parsed.scheme.equals("content", ignoreCase = true)) {
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(parsed, mimeType)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            appContext.startActivity(intent)
                        } else {
                            Log.w(TAG, "Blocked non-content URI in openDownloadedFile: ${parsed.scheme}")
                        }
                    } catch (e: Exception) {
                        Log.w(TAG, "Cannot open downloaded file: ${e.message}")
                    }
                }
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }

    // --- Tab Session, Split View, Zen Glance & Container Isolation ---

    private fun switchTab(
        tabId: String,
        url: String,
        isPrivate: Boolean,
        desktopMode: Boolean,
        contextId: String?,
        loadIfNew: Boolean,
        forceLoad: Boolean = false
    ) {
        val rt = ensureRuntimeInitialized()
        activeTabId?.let { prevId ->
            if (prevId != tabId) {
                sessions[prevId]?.session?.let { prev ->
                    rt.webExtensionController.setTabActive(prev, false)
                    if (prevId != splitTabId) {
                        val keepForMedia =
                            prev === activeMediaGeckoSession && (isInPipMode || (isMediaPlaying && backgroundPlayEnabled))
                        if (!keepForMedia) {
                            prev.setActive(false)
                        }
                        prev.setFocused(false)
                        prev.setPriorityHint(GeckoSession.PRIORITY_DEFAULT)
                    }
                }
            }
        }

        activeTabId = tabId
        resetChromeVisibility(tabId)
        val managed = getOrCreateManagedSession(tabId, url, isPrivate, desktopMode, contextId)
        managed.lastActivatedAt = System.currentTimeMillis()
        val createdFresh = ensureSessionOpen(managed, rt)
        val session = managed.session!!
        attachSessionToSlot("primary", session)

        val isWebUrl = url.isNotEmpty() && !url.startsWith("aether://")
        if (forceLoad && isWebUrl) {
            managed.lastUrl = url
            session.loadUri(url)
        } else if (createdFresh) {
            val saved = managed.savedState ?: loadSessionStateFromDisk(tabId)
            if (saved != null && !forceLoad) {
                managed.savedState = null
                managed.hasDiskSavedState = false
                session.restoreState(saved)
            } else if (loadIfNew && isWebUrl) {
                managed.lastUrl = url
                session.loadUri(url)
            }
        } else if (loadIfNew && isWebUrl && managed.lastUrl.isEmpty()) {
            managed.lastUrl = url
            session.loadUri(url)
        }
    }

    private fun attachSplitTab(
        tabId: String,
        url: String,
        isPrivate: Boolean,
        desktopMode: Boolean,
        contextId: String?
    ) {
        val rt = ensureRuntimeInitialized()
        splitTabId = tabId
        val managed = getOrCreateManagedSession(tabId, url, isPrivate, desktopMode, contextId)
        managed.lastActivatedAt = System.currentTimeMillis()
        val createdFresh = ensureSessionOpen(managed, rt)
        val session = managed.session!!
        attachSessionToSlot("secondary", session)

        if (createdFresh) {
            val saved = managed.savedState ?: loadSessionStateFromDisk(tabId)
            if (saved != null) {
                managed.savedState = null
                managed.hasDiskSavedState = false
                session.restoreState(saved)
            } else if (url.isNotEmpty() && !url.startsWith("aether://")) {
                managed.lastUrl = url
                session.loadUri(url)
            }
        }
    }

    private fun detachSplit() {
        val prevSplit = splitTabId
        splitTabId = null
        val prevSession = prevSplit?.let { sessions[it]?.session }
        val secondaryView = geckoViews["secondary"]
        if (secondaryView != null && (prevSession == null || secondaryView.session === prevSession)) {
            secondaryView.releaseSession()
        }
        if (prevSplit != null && prevSplit != activeTabId) {
            prevSession?.let { s ->
                val keepForMedia =
                    s === activeMediaGeckoSession && (isInPipMode || (isMediaPlaying && backgroundPlayEnabled))
                if (!keepForMedia) {
                    s.setActive(false)
                }
                s.setPriorityHint(GeckoSession.PRIORITY_DEFAULT)
            }
        }
    }

    private fun openGlance(url: String, isPrivate: Boolean, contextId: String?) {
        closeGlance()
        val rt = ensureRuntimeInitialized()
        // Demote primary focus & priority while floating Glance is active (avoids 3x PRIORITY_HIGH)
        activeTabId?.let { id ->
            sessions[id]?.session?.let { primary ->
                try {
                    primary.setFocused(false)
                    primary.setPriorityHint(GeckoSession.PRIORITY_DEFAULT)
                } catch (_: Exception) {}
            }
        }
        val managed = ManagedSession(
            tabId = "__glance__",
            session = null,
            isPrivate = isPrivate,
            desktopMode = false,
            contextId = contextId,
            lastUrl = url
        )
        val session = createConfiguredSession(managed)
        session.open(rt)
        managed.session = session
        glanceSession = managed
        attachSessionToSlot("glance", session)
        session.loadUri(url)
    }

    private fun promoteGlanceToTab(newTabId: String) {
        val g = glanceSession ?: return
        glanceSession = null
        val rt = ensureRuntimeInitialized()
        // Deactivate previous primary session so WebExtensions see only one active tab
        activeTabId?.let { prevId ->
            sessions[prevId]?.session?.let { prev ->
                rt.webExtensionController.setTabActive(prev, false)
                if (prevId != splitTabId &&
                    !(prev === activeMediaGeckoSession && (isInPipMode || (isMediaPlaying && backgroundPlayEnabled)))
                ) {
                    prev.setActive(false)
                }
                prev.setFocused(false)
                prev.setPriorityHint(GeckoSession.PRIORITY_DEFAULT)
            }
        }
        val glanceView = geckoViews["glance"]
        if (glanceView != null && glanceView.session === g.session) {
            glanceView.releaseSession()
        }
        val prevBack = g.lastCanGoBack
        val prevForward = g.lastCanGoForward
        val prevSecure = g.lastIsSecure
        val promoted = g.copy(
            tabId = newTabId,
            lastActivatedAt = System.currentTimeMillis(),
            lastCanGoBack = prevBack,
            lastCanGoForward = prevForward,
            lastIsSecure = prevSecure
        )
        sessions[newTabId] = promoted
        activeTabId = newTabId
        resetChromeVisibility(newTabId)
        promoted.session?.let { s ->
            attachDelegates(s, promoted)
            attachSessionToSlot("primary", s)
        }
        // Re-emit cached nav/security state so promoted tab shows back history & HTTPS lock icon immediately
        if (prevBack != null) {
            emitEvent(mapOf("type" to "navigationState", "tabId" to newTabId, "canGoBack" to prevBack))
        }
        if (prevForward != null) {
            emitEvent(mapOf("type" to "navigationState", "tabId" to newTabId, "canGoForward" to prevForward))
        }
        if (prevSecure != null) {
            emitEvent(mapOf("type" to "securityChange", "tabId" to newTabId, "isSecure" to prevSecure))
        }
    }

    private fun closeGlance() {
        val g = glanceSession ?: return
        glanceSession = null
        val closing = g.session
        val glanceView = geckoViews["glance"]
        if (glanceView != null && glanceView.session === closing) {
            glanceView.releaseSession()
        }
        try {
            closing?.close()
        } catch (_: Exception) {}
        g.session = null
        // Restore primary session priority & focus when Glance closes
        if (!isDisposed) {
            activeTabId?.let { id ->
                sessions[id]?.session?.let { primary ->
                    if (primary.isOpen && geckoViews["primary"]?.session === primary) {
                        try {
                            primary.setPriorityHint(GeckoSession.PRIORITY_HIGH)
                            primary.setFocused(true)
                        } catch (_: Exception) {}
                    }
                }
            }
        }
    }

    private fun getOrCreateManagedSession(
        tabId: String,
        url: String,
        isPrivate: Boolean,
        desktopMode: Boolean,
        contextId: String?
    ): ManagedSession {
        return sessions.getOrPut(tabId) {
            ManagedSession(
                tabId = tabId,
                session = null,
                isPrivate = isPrivate,
                desktopMode = desktopMode,
                contextId = contextId,
                lastUrl = url
            )
        }.also {
            it.isPrivate = isPrivate
            it.desktopMode = desktopMode
            it.contextId = contextId
        }
    }

    private fun ensureSessionOpen(managed: ManagedSession, rt: GeckoRuntime): Boolean {
        if (managed.session == null || !managed.session!!.isOpen) {
            managed.lastCanGoBack = null
            managed.lastCanGoForward = null
            val s = createConfiguredSession(managed)
            s.open(rt)
            managed.session = s
            return true
        }
        return false
    }

    // --- Disk-backed SessionState cache for sleeping tabs ---

    private fun sessionStateFile(tabId: String): File {
        val safeId = tabId.replace(Regex("[^a-zA-Z0-9_-]"), "_").take(96).ifEmpty { "tab" }
        return File(sessionStateDir, "$safeId.json")
    }

    private fun persistSessionStateToDisk(tabId: String, state: GeckoSession.SessionState) {
        val serialized = try {
            state.toString()
        } catch (_: Exception) {
            return
        }
        if (serialized.isEmpty()) return
        inFlightSleepStates[tabId] = serialized
        if (isDisposed) return
        try {
            ioExecutor.execute {
                try {
                    val target = sessionStateFile(tabId)
                    val tmp = File(sessionStateDir, "${target.name}.tmp")
                    tmp.writeText(serialized)
                    if (!tmp.renameTo(target)) {
                        target.writeText(serialized)
                        tmp.delete()
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "persistSessionStateToDisk failed: ${e.message}")
                } finally {
                    inFlightSleepStates.remove(tabId, serialized)
                }
            }
        } catch (_: Exception) {}
    }

    private fun loadSessionStateFromDisk(tabId: String): GeckoSession.SessionState? {
        val serialized = inFlightSleepStates[tabId] ?: run {
            val file = sessionStateFile(tabId)
            if (!file.exists()) return null
            try {
                file.readText()
            } catch (_: Exception) {
                null
            }
        }
        if (serialized.isNullOrEmpty()) return null
        return try {
            GeckoSession.SessionState.fromString(serialized)
        } catch (_: Exception) {
            null
        }
    }

    private fun deleteSessionStateFile(tabId: String) {
        inFlightSleepStates.remove(tabId)
        if (isDisposed) return
        try {
            ioExecutor.execute {
                try {
                    val file = sessionStateFile(tabId)
                    if (file.exists()) file.delete()
                } catch (_: Exception) {}
            }
        } catch (_: Exception) {}
    }

    private fun finishSleepClose(managed: ManagedSession, session: GeckoSession) {
        managed.pendingSleepClose?.let { mainHandler.removeCallbacks(it) }
        managed.pendingSleepClose = null
        if (managed.sleepClosingSession === session) {
            managed.sleepClosingSession = null
        }
        val leftover = managed.savedState
        if (!managed.isPrivate && leftover != null && !managed.hasDiskSavedState) {
            persistSessionStateToDisk(managed.tabId, leftover)
            managed.hasDiskSavedState = true
            managed.savedState = null
        }
        try {
            if (session.isOpen) session.close()
        } catch (_: Exception) {}
    }

    private fun sleepTab(tabId: String) {
        if (tabId == activeTabId || tabId == splitTabId) return
        val managed = sessions[tabId] ?: return
        val s = managed.session ?: return
        if (s === activeMediaGeckoSession && (isInPipMode || (isMediaPlaying && backgroundPlayEnabled))) return
        managed.session = null
        managed.sleepClosingSession = s
        managed.hasDiskSavedState = false
        managed.pendingSleepClose?.let { mainHandler.removeCallbacks(it) }
        val fallback = Runnable { finishSleepClose(managed, s) }
        managed.pendingSleepClose = fallback
        mainHandler.postDelayed(fallback, SLEEP_FLUSH_TIMEOUT_MS)
        try {
            s.setActive(false)
            s.setPriorityHint(GeckoSession.PRIORITY_DEFAULT)
            s.flushSessionState()
        } catch (e: Exception) {
            Log.w(TAG, "sleepTab error: ${e.message}")
            finishSleepClose(managed, s)
        }
    }

    @androidx.annotation.OptIn(markerClass = [org.mozilla.geckoview.ExperimentalGeckoViewApi::class])
    private fun closeTab(tabId: String) {
        val managed = sessions.remove(tabId)
        blockedBatches.remove(tabId)
        deleteSessionStateFile(tabId)
        if (managed == null) return

        managed.pendingSleepClose?.let { mainHandler.removeCallbacks(it) }
        managed.pendingSleepClose = null
        val closingSleep = managed.sleepClosingSession
        managed.sleepClosingSession = null
        if (closingSleep != null) {
            try {
                if (closingSleep.isOpen) closingSleep.close()
            } catch (_: Exception) {}
        }

        val closing = managed.session
        if (closing === activeMediaGeckoSession) {
            activeMediaGeckoSession = null
            activeMediaSession = null
            activeMediaTabId = null
            isMediaPlaying = false
            abandonMediaAudioFocus()
            MediaPlaybackService.stopService(appContext)
            pipHost?.updateAutoPip(false, videoAspectWidth, videoAspectHeight)
        }
        if (activeTabId == tabId) {
            val primaryView = geckoViews["primary"]
            if (primaryView != null && primaryView.session === closing) {
                primaryView.releaseSession()
            }
            activeTabId = null
        }
        if (splitTabId == tabId) {
            val secondaryView = geckoViews["secondary"]
            if (secondaryView != null && secondaryView.session === closing) {
                secondaryView.releaseSession()
            }
            splitTabId = null
        }
        try {
            closing?.sessionPictureInPicture?.setKeepActive(false)
            closing?.close()
        } catch (_: Exception) {}
        managed.session = null
        managed.savedState = null
    }

    private fun createConfiguredSession(managed: ManagedSession): GeckoSession {
        val builder = GeckoSessionSettings.Builder()
            .usePrivateMode(managed.isPrivate)
            .useTrackingProtection(true)
            // Default to suspending media on inactive tabs so background tabs don't hold
            // hardware MediaCodec decoders; enabled dynamically ONLY on active playing / PiP session.
            .suspendMediaWhenInactive(true)
            .userAgentMode(
                if (managed.desktopMode) GeckoSessionSettings.USER_AGENT_MODE_DESKTOP
                else GeckoSessionSettings.USER_AGENT_MODE_MOBILE
            )
            .viewportMode(
                if (managed.desktopMode) GeckoSessionSettings.VIEWPORT_MODE_DESKTOP
                else GeckoSessionSettings.VIEWPORT_MODE_MOBILE
            )

        // Real Zen-style Workspace Container Isolation (separate cookies/storage per Space!)
        if (!managed.isPrivate && !managed.contextId.isNullOrBlank()) {
            builder.contextId(managed.contextId)
        }

        val session = GeckoSession(builder.build())
        attachDelegates(session, managed)
        return session
    }

    private fun handleNativeScroll(tabId: String, scrollY: Int, managed: ManagedSession) {
        if (tabId == "__glance__" || tabId != activeTabId || !autoHideChromeEnabled) {
            managed.lastScrollY = scrollY
            return
        }
        val dy = scrollY - managed.lastScrollY
        managed.lastScrollY = scrollY
        val density = appContext.resources.displayMetrics.density.coerceAtLeast(1f)
        val topThreshold = (16f * density).toInt()
        if (scrollY <= topThreshold) {
            scrollDeltaAccum = 0f
            if (chromeHidden) {
                chromeHidden = false
                emitEvent(mapOf("type" to "chromeVisibility", "hidden" to false))
            }
            return
        }
        if ((dy > 0 && scrollDeltaAccum < 0f) || (dy < 0 && scrollDeltaAccum > 0f)) {
            scrollDeltaAccum = 0f
        }
        scrollDeltaAccum += dy.toFloat()
        val hideThreshold = 40f * density
        val showThreshold = -28f * density
        if (!chromeHidden && scrollDeltaAccum > hideThreshold) {
            chromeHidden = true
            scrollDeltaAccum = 0f
            emitEvent(mapOf("type" to "chromeVisibility", "hidden" to true))
        } else if (chromeHidden && scrollDeltaAccum < showThreshold) {
            chromeHidden = false
            scrollDeltaAccum = 0f
            emitEvent(mapOf("type" to "chromeVisibility", "hidden" to false))
        }
    }

    private fun attachDelegates(session: GeckoSession, managed: ManagedSession) {
        val tabId = managed.tabId

        session.mediaSessionDelegate = object : MediaSession.Delegate {
            override fun onActivated(session: GeckoSession, mediaSession: MediaSession) {
                activeMediaSession = mediaSession
                activeMediaGeckoSession = session
                activeMediaTabId = tabId
            }

            override fun onDeactivated(session: GeckoSession, mediaSession: MediaSession) {
                setSessionMediaKeepAlive(session, false)
                if (activeMediaSession === mediaSession) {
                    activeMediaSession = null
                    activeMediaGeckoSession = null
                    activeMediaTabId = null
                    isMediaPlaying = false
                    cancelPipPlaybackRecovery()
                    abandonMediaAudioFocus()
                    MediaPlaybackService.stopService(appContext)
                    pipHost?.updateAutoPip(false, videoAspectWidth, videoAspectHeight)
                    emitEvent(mapOf("type" to "mediaState", "playing" to false, "title" to ""))
                }
            }

            override fun onMetadata(
                session: GeckoSession,
                mediaSession: MediaSession,
                meta: MediaSession.Metadata
            ) {
                activeMediaSession = mediaSession
                activeMediaGeckoSession = session
                activeMediaTabId = tabId
                mediaTitle = meta.title ?: managed.lastUrl
                mediaArtist = meta.artist ?: "Aether Media"
                if (backgroundPlayEnabled && isMediaPlaying) {
                    MediaPlaybackService.updateNotification(appContext, mediaTitle, mediaArtist, true)
                }
                emitEvent(
                    mapOf(
                        "type" to "mediaState",
                        "playing" to isMediaPlaying,
                        "muted" to isMediaMuted,
                        "title" to mediaTitle,
                        "artist" to mediaArtist,
                        "tabId" to tabId
                    )
                )
            }

            override fun onPlay(session: GeckoSession, mediaSession: MediaSession) {
                val now = System.currentTimeMillis()
                val prevSession = activeMediaGeckoSession
                if (prevSession != null && prevSession !== session) {
                    setSessionMediaKeepAlive(prevSession, false)
                }
                val wasPlaying = isMediaPlaying
                activeMediaSession = mediaSession
                activeMediaGeckoSession = session
                activeMediaTabId = tabId
                isMediaPlaying = true
                lastMediaPlayingAtMs = now
                // Clear userPausedInPip ONLY when this play is outside a recent explicit pause command
                if (now - pipPauseCommandAtMs >= 800L) {
                    userPausedInPip = false
                }
                // Reset consecutive recovery counter ONLY after sustained playback (>= 3s since last recovery)
                if (pipLastRecoveryAtMs > 0L && (now - pipLastRecoveryAtMs) >= 3000L) {
                    pipRecoveryAttempts = 0
                }
                cancelPipPlaybackRecovery()
                requestMediaAudioFocus(force = false)
                if (backgroundPlayEnabled || autoPipEnabled || isInPipMode || preparingForPip) {
                    setSessionMediaKeepAlive(session, true)
                }
                if (backgroundPlayEnabled && !wasPlaying) {
                    pipHost?.ensureNotificationPermission()
                    MediaPlaybackService.updateNotification(
                        appContext,
                        mediaTitle.ifBlank { "Playing Media" },
                        mediaArtist.ifBlank { "Aether Browser" },
                        true
                    )
                }
                pipHost?.updateAutoPip(shouldAutoEnterPip(), videoAspectWidth, videoAspectHeight)
                emitEvent(
                    mapOf(
                        "type" to "mediaState",
                        "playing" to true,
                        "muted" to isMediaMuted,
                        "title" to mediaTitle,
                        "artist" to mediaArtist,
                        "tabId" to tabId
                    )
                )
            }

            override fun onPause(session: GeckoSession, mediaSession: MediaSession) {
                val now = System.currentTimeMillis()
                val wasActivelyPlaying = isMediaPlaying
                val inPipTransition = isInPipMode || preparingForPip
                val recentPlay = wasActivelyPlaying ||
                    wasPlayingBeforePip ||
                    (now - lastMediaPlayingAtMs < 3500L)
                val withinPauseCmd = (now - pipPauseCommandAtMs) < 1200L
                val canRecover = inPipTransition &&
                    !userPausedInPip &&
                    !withinPauseCmd &&
                    !audioFocusLostBySystem &&
                    recentPlay &&
                    pipRecoveryAttempts < 2 &&
                    pipAutoResumedSinceEntry < 3

                if (!inPipTransition) {
                    setSessionMediaKeepAlive(session, false)
                }
                if (activeMediaSession === mediaSession) {
                    isMediaPlaying = false
                    if (canRecover) {
                        setSessionMediaKeepAlive(session, true)
                        schedulePipPlaybackRecovery(200L)
                    } else {
                        if (backgroundPlayEnabled) {
                            MediaPlaybackService.updateNotification(
                                appContext,
                                mediaTitle.ifBlank { "Paused Media" },
                                mediaArtist.ifBlank { "Aether Browser" },
                                false
                            )
                        }
                        pipHost?.updateAutoPip(
                            if (isInPipMode) autoPipEnabled else false,
                            videoAspectWidth,
                            videoAspectHeight
                        )
                    }
                    emitEvent(
                        mapOf(
                            "type" to "mediaState",
                            "playing" to false,
                            "muted" to isMediaMuted,
                            "title" to mediaTitle,
                            "artist" to mediaArtist,
                            "tabId" to tabId
                        )
                    )
                }
            }

            override fun onStop(session: GeckoSession, mediaSession: MediaSession) {
                setSessionMediaKeepAlive(session, false)
                if (activeMediaSession === mediaSession) {
                    isMediaPlaying = false
                    isMediaMuted = false
                    cancelPipPlaybackRecovery()
                    abandonMediaAudioFocus()
                    MediaPlaybackService.stopService(appContext)
                    pipHost?.updateAutoPip(false, videoAspectWidth, videoAspectHeight)
                    emitEvent(
                        mapOf(
                            "type" to "mediaState",
                            "playing" to false,
                            "muted" to false,
                            "title" to "",
                            "tabId" to ""
                        )
                    )
                }
            }

            override fun onFullscreen(
                session: GeckoSession,
                mediaSession: MediaSession,
                enabled: Boolean,
                meta: MediaSession.ElementMetadata?
            ) {
                if (meta != null && meta.width > 0 && meta.height > 0) {
                    videoAspectWidth = meta.width.toInt()
                    videoAspectHeight = meta.height.toInt()
                    pipHost?.updateAutoPip(shouldAutoEnterPip(), videoAspectWidth, videoAspectHeight)
                }
            }
        }

        session.navigationDelegate = object : GeckoSession.NavigationDelegate {
            override fun onLocationChange(
                session: GeckoSession,
                url: String?,
                perms: MutableList<GeckoSession.PermissionDelegate.ContentPermission>,
                hasUserGesture: Boolean
            ) {
                if (!url.isNullOrEmpty()) {
                    val prevUrl = managed.lastUrl
                    managed.lastUrl = url
                    // Reset auto-hide chrome on SPA route changes so short pages never get stuck without bottom bar
                    if (prevUrl != url) {
                        val prevBase = prevUrl.substringBefore('#')
                        val nextBase = url.substringBefore('#')
                        if (prevBase != nextBase) {
                            managed.lastScrollY = 0
                            resetChromeVisibility(tabId)
                        }
                    }
                    emitEvent(mapOf("type" to "locationChange", "tabId" to tabId, "url" to url))
                }
            }

            override fun onCanGoBack(session: GeckoSession, canGoBack: Boolean) {
                if (managed.lastCanGoBack != canGoBack) {
                    managed.lastCanGoBack = canGoBack
                    emitEvent(mapOf("type" to "navigationState", "tabId" to tabId, "canGoBack" to canGoBack))
                }
            }

            override fun onCanGoForward(session: GeckoSession, canGoForward: Boolean) {
                if (managed.lastCanGoForward != canGoForward) {
                    managed.lastCanGoForward = canGoForward
                    emitEvent(mapOf("type" to "navigationState", "tabId" to tabId, "canGoForward" to canGoForward))
                }
            }

            override fun onLoadRequest(
                session: GeckoSession,
                request: GeckoSession.NavigationDelegate.LoadRequest
            ): GeckoResult<AllowOrDeny> {
                val uri = request.uri
                val lower = uri.lowercase()
                if (lower.startsWith("https://") &&
                    (lower.endsWith(".xpi") ||
                        (lower.contains("addons.mozilla.org") && lower.contains("/downloads/file/") && lower.contains(".xpi")))
                ) {
                    emitEvent(mapOf("type" to "xpiDetected", "url" to uri))
                    return GeckoResult.fromValue(AllowOrDeny.DENY)
                }
                // Handle external app schemes (mailto:, tel:, sms:, geo:, market:, intent://) cleanly
                val scheme = lower.substringBefore(':', "")
                val internalSchemes = setOf("http", "https", "about", "data", "blob", "javascript", "moz-extension", "resource")
                if (scheme.isNotEmpty() && scheme !in internalSchemes && scheme != "file" && scheme != "content") {
                    if (scheme == "intent") {
                        try {
                            val parsedIntent = Intent.parseUri(uri, Intent.URI_INTENT_SCHEME).apply {
                                addCategory(Intent.CATEGORY_BROWSABLE)
                                component = null
                                selector = null
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            val fallbackUrl = parsedIntent.getStringExtra("browser_fallback_url")
                            val pm = appContext.packageManager
                            if (parsedIntent.resolveActivity(pm) != null) {
                                appContext.startActivity(parsedIntent)
                                return GeckoResult.fromValue(AllowOrDeny.DENY)
                            } else if (!fallbackUrl.isNullOrBlank() &&
                                (fallbackUrl.startsWith("https://", ignoreCase = true) ||
                                    fallbackUrl.startsWith("http://", ignoreCase = true))
                            ) {
                                session.loadUri(fallbackUrl)
                                return GeckoResult.fromValue(AllowOrDeny.DENY)
                            }
                        } catch (e: Exception) {
                            Log.w(TAG, "Failed to handle intent URI: ${e.message}")
                        }
                        return GeckoResult.fromValue(AllowOrDeny.DENY)
                    } else if (scheme in setOf("mailto", "tel", "sms", "smsto", "geo", "market", "whatsapp", "tg")) {
                        try {
                            val extIntent = Intent(Intent.ACTION_VIEW, Uri.parse(uri)).apply {
                                addCategory(Intent.CATEGORY_BROWSABLE)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            appContext.startActivity(extIntent)
                            return GeckoResult.fromValue(AllowOrDeny.DENY)
                        } catch (e: Exception) {
                            Log.w(TAG, "No handler for external scheme $scheme: ${e.message}")
                            return GeckoResult.fromValue(AllowOrDeny.DENY)
                        }
                    }
                }
                return GeckoResult.fromValue(AllowOrDeny.ALLOW)
            }

            override fun onNewSession(
                session: GeckoSession,
                uri: String
            ): GeckoResult<GeckoSession> {
                val lower = uri.trim().lowercase()
                if (lower.startsWith("https://") || lower.startsWith("http://") || lower == "about:blank" || lower.isEmpty()) {
                    val rt = ensureRuntimeInitialized()
                    val childTabId = "tab_pop_${System.currentTimeMillis()}_${UUID.randomUUID().toString().take(6)}"
                    val childManaged = ManagedSession(
                        tabId = childTabId,
                        session = null,
                        isPrivate = managed.isPrivate,
                        desktopMode = managed.desktopMode,
                        contextId = managed.contextId,
                        lastUrl = if (lower == "about:blank" || lower.isEmpty()) "about:blank" else uri,
                        lastActivatedAt = System.currentTimeMillis()
                    )
                    val childSession = createConfiguredSession(childManaged)
                    childSession.open(rt)
                    childManaged.session = childSession
                    sessions[childTabId] = childManaged
                    emitEvent(
                        mapOf(
                            "type" to "newTabRequest",
                            "tabId" to childTabId,
                            "url" to (if (uri.isBlank()) "about:blank" else uri),
                            "openerTabId" to tabId,
                            "adopted" to true
                        )
                    )
                    return GeckoResult.fromValue(childSession)
                }
                return GeckoResult.fromValue(null)
            }
        }

        session.progressDelegate = object : GeckoSession.ProgressDelegate {
            override fun onPageStart(session: GeckoSession, url: String) {
                managed.lastScrollY = 0
                resetChromeVisibility(tabId)
                emitEvent(mapOf("type" to "pageStart", "tabId" to tabId, "url" to url))
            }

            override fun onPageStop(session: GeckoSession, success: Boolean) {
                // Do NOT reset chrome visibility on onPageStop (late image/script loads would pop bar up mid-scroll)
                flushBlockedBatchForTab(tabId)
                emitEvent(mapOf("type" to "pageStop", "tabId" to tabId, "success" to success))
            }

            override fun onProgressChange(session: GeckoSession, progress: Int) {
                emitEvent(mapOf("type" to "progressChange", "tabId" to tabId, "progress" to progress))
            }

            override fun onSecurityChange(
                session: GeckoSession,
                securityInfo: GeckoSession.ProgressDelegate.SecurityInformation
            ) {
                managed.lastIsSecure = securityInfo.isSecure
                emitEvent(
                    mapOf(
                        "type" to "securityChange",
                        "tabId" to tabId,
                        "isSecure" to securityInfo.isSecure
                    )
                )
            }

            override fun onSessionStateChange(
                session: GeckoSession,
                sessionState: GeckoSession.SessionState
            ) {
                if (managed.sleepClosingSession === session) {
                    if (!managed.isPrivate) {
                        persistSessionStateToDisk(tabId, sessionState)
                        managed.hasDiskSavedState = true
                        managed.savedState = null
                    } else {
                        managed.savedState = sessionState
                    }
                    finishSleepClose(managed, session)
                } else {
                    managed.savedState = sessionState
                }
            }
        }

        session.contentDelegate = object : GeckoSession.ContentDelegate {
            override fun onTitleChange(session: GeckoSession, title: String?) {
                if (!title.isNullOrBlank()) {
                    emitEvent(mapOf("type" to "titleChange", "tabId" to tabId, "title" to title))
                }
            }

            override fun onFullScreen(session: GeckoSession, fullScreen: Boolean) {
                emitEvent(mapOf("type" to "fullScreen", "tabId" to tabId, "fullScreen" to fullScreen))
            }

            override fun onCloseRequest(session: GeckoSession) {
                emitEvent(mapOf("type" to "closeTabRequest", "tabId" to tabId))
            }

            override fun onContextMenu(
                session: GeckoSession,
                screenX: Int,
                screenY: Int,
                element: GeckoSession.ContentDelegate.ContextElement
            ) {
                val link = element.linkUri ?: ""
                val img = if (element.type == GeckoSession.ContentDelegate.ContextElement.TYPE_IMAGE) {
                    element.srcUri ?: ""
                } else ""
                if (link.isNotEmpty() || img.isNotEmpty()) {
                    emitEvent(
                        mapOf(
                            "type" to "contextMenu",
                            "tabId" to tabId,
                            "linkUrl" to link,
                            "imageUrl" to img,
                            "title" to (element.title ?: element.linkText ?: "")
                        )
                    )
                }
            }

            override fun onExternalResponse(session: GeckoSession, response: WebResponse) {
                val uri = response.uri
                val mime = response.headers["Content-Type"] ?: "application/octet-stream"
                val disp = response.headers["Content-Disposition"]
                val filename = URLUtil.guessFileName(uri, disp, mime)
                if (uri.startsWith("https://", ignoreCase = true) && filename.lowercase().endsWith(".xpi")) {
                    emitEvent(mapOf("type" to "xpiDetected", "url" to uri))
                } else if (response.body != null) {
                    // Stream authenticated, private-session, blob:, and data: downloads directly from Gecko's response body
                    streamWebResponseDownload(uri, filename, mime, response.body!!, managed.isPrivate)
                } else {
                    enqueueSystemDownload(uri, filename, mime)
                }
            }
        }

        session.permissionDelegate = object : GeckoSession.PermissionDelegate {
            override fun onAndroidPermissionsRequest(
                session: GeckoSession,
                permissions: Array<out String>?,
                callback: GeckoSession.PermissionDelegate.Callback
            ) {
                val perms = permissions?.map { it }?.toTypedArray() ?: emptyArray()
                val host = pipHost
                if (host == null || perms.isEmpty()) {
                    callback.reject()
                    return
                }
                host.requestRuntimePermissions(perms) { granted ->
                    if (granted) callback.grant() else callback.reject()
                }
            }

            override fun onContentPermissionRequest(
                session: GeckoSession,
                perm: GeckoSession.PermissionDelegate.ContentPermission
            ): GeckoResult<Int> {
                val decision = when (perm.permission) {
                    GeckoSession.PermissionDelegate.PERMISSION_MEDIA_KEY_SYSTEM_ACCESS,
                    GeckoSession.PermissionDelegate.PERMISSION_AUTOPLAY_INAUDIBLE,
                    GeckoSession.PermissionDelegate.PERMISSION_AUTOPLAY_AUDIBLE,
                    GeckoSession.PermissionDelegate.PERMISSION_STORAGE_ACCESS ->
                        GeckoSession.PermissionDelegate.ContentPermission.VALUE_ALLOW
                    else -> GeckoSession.PermissionDelegate.ContentPermission.VALUE_DENY
                }
                return GeckoResult.fromValue(decision)
            }

            override fun onMediaPermissionRequest(
                session: GeckoSession,
                uri: String,
                video: Array<out GeckoSession.PermissionDelegate.MediaSource>?,
                audio: Array<out GeckoSession.PermissionDelegate.MediaSource>?,
                callback: GeckoSession.PermissionDelegate.MediaCallback
            ) {
                val needed = ArrayList<String>()
                if (!video.isNullOrEmpty()) needed.add(android.Manifest.permission.CAMERA)
                if (!audio.isNullOrEmpty()) needed.add(android.Manifest.permission.RECORD_AUDIO)
                val host = pipHost
                if (host == null || needed.isEmpty()) {
                    callback.reject()
                    return
                }
                host.requestRuntimePermissions(needed.toTypedArray()) { granted ->
                    if (granted) {
                        callback.grant(video?.firstOrNull(), audio?.firstOrNull())
                    } else {
                        callback.reject()
                    }
                }
            }
        }

        session.contentBlockingDelegate = object : ContentBlocking.Delegate {
            override fun onContentBlocked(
                session: GeckoSession,
                event: ContentBlocking.BlockEvent
            ) {
                recordBlockedContent(tabId, event.uri, 1)
            }
        }

        session.scrollDelegate = object : GeckoSession.ScrollDelegate {
            override fun onScrollChanged(session: GeckoSession, scrollX: Int, scrollY: Int) {
                handleNativeScroll(tabId, scrollY, managed)
            }
        }

        session.promptDelegate = object : GeckoSession.PromptDelegate {
            override fun onAlertPrompt(
                session: GeckoSession,
                prompt: GeckoSession.PromptDelegate.AlertPrompt
            ): GeckoResult<GeckoSession.PromptDelegate.PromptResponse> {
                val res = GeckoResult<GeckoSession.PromptDelegate.PromptResponse>()
                val id = UUID.randomUUID().toString()
                pendingJsPrompts[id] = prompt to res
                emitEvent(
                    mapOf(
                        "type" to "jsPrompt",
                        "promptId" to id,
                        "promptType" to "alert",
                        "title" to (prompt.title ?: "Alert"),
                        "message" to (prompt.message ?: "")
                    )
                )
                return res
            }

            override fun onButtonPrompt(
                session: GeckoSession,
                prompt: GeckoSession.PromptDelegate.ButtonPrompt
            ): GeckoResult<GeckoSession.PromptDelegate.PromptResponse> {
                val res = GeckoResult<GeckoSession.PromptDelegate.PromptResponse>()
                val id = UUID.randomUUID().toString()
                pendingJsPrompts[id] = prompt to res
                emitEvent(
                    mapOf(
                        "type" to "jsPrompt",
                        "promptId" to id,
                        "promptType" to "confirm",
                        "title" to (prompt.title ?: "Confirm"),
                        "message" to (prompt.message ?: "")
                    )
                )
                return res
            }

            override fun onTextPrompt(
                session: GeckoSession,
                prompt: GeckoSession.PromptDelegate.TextPrompt
            ): GeckoResult<GeckoSession.PromptDelegate.PromptResponse> {
                val res = GeckoResult<GeckoSession.PromptDelegate.PromptResponse>()
                val id = UUID.randomUUID().toString()
                pendingJsPrompts[id] = prompt to res
                emitEvent(
                    mapOf(
                        "type" to "jsPrompt",
                        "promptId" to id,
                        "promptType" to "text",
                        "title" to (prompt.title ?: "Prompt"),
                        "message" to (prompt.message ?: ""),
                        "defaultValue" to (prompt.defaultValue ?: "")
                    )
                )
                return res
            }

            override fun onChoicePrompt(
                session: GeckoSession,
                prompt: GeckoSession.PromptDelegate.ChoicePrompt
            ): GeckoResult<GeckoSession.PromptDelegate.PromptResponse> {
                val res = GeckoResult<GeckoSession.PromptDelegate.PromptResponse>()
                val id = UUID.randomUUID().toString()
                pendingJsPrompts[id] = prompt to res
                emitEvent(
                    mapOf(
                        "type" to "jsPrompt",
                        "promptId" to id,
                        "promptType" to "choice",
                        "title" to (prompt.title ?: "Select"),
                        "message" to (prompt.message ?: ""),
                        "choices" to prompt.choices.map { it.label }
                    )
                )
                return res
            }

            override fun onFilePrompt(
                session: GeckoSession,
                prompt: GeckoSession.PromptDelegate.FilePrompt
            ): GeckoResult<GeckoSession.PromptDelegate.PromptResponse> {
                val res = GeckoResult<GeckoSession.PromptDelegate.PromptResponse>()
                val host = pipHost
                if (host == null) {
                    res.complete(prompt.dismiss())
                    return res
                }
                val mimes = prompt.mimeTypes?.filterNotNull()?.toTypedArray() ?: arrayOf("*/*")
                val multiple = prompt.type == GeckoSession.PromptDelegate.FilePrompt.Type.MULTIPLE
                host.launchFilePicker(mimes, multiple) { uris ->
                    try {
                        if (uris == null || uris.isEmpty()) {
                            res.complete(prompt.dismiss())
                        } else if (multiple) {
                            res.complete(prompt.confirm(appContext, uris))
                        } else {
                            res.complete(prompt.confirm(appContext, uris[0]))
                        }
                    } catch (_: Exception) {
                        res.complete(prompt.dismiss())
                    }
                }
                return res
            }
        }
    }

    private fun streamWebResponseDownload(
        url: String,
        filename: String,
        mimeType: String,
        body: InputStream,
        isPrivate: Boolean
    ) {
        if (isDisposed) {
            try { body.close() } catch (_: Exception) {}
            return
        }
        val safeFilename = sanitizeDownloadFilename(filename)
        val idStr = "dl_${System.currentTimeMillis()}_${UUID.randomUUID().toString().take(6)}"
        emitEvent(
            mapOf(
                "type" to "downloadStarted",
                "id" to idStr,
                "filename" to safeFilename,
                "url" to url,
                "mimeType" to mimeType,
                "isPrivate" to isPrivate
            )
        )
        ioExecutor.execute {
            try {
                val savedUri: String
                var totalBytes = 0L
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val values = ContentValues().apply {
                        put(MediaStore.Downloads.DISPLAY_NAME, safeFilename)
                        put(MediaStore.Downloads.MIME_TYPE, mimeType.ifBlank { "application/octet-stream" })
                        put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                    }
                    val resolver = appContext.contentResolver
                    val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                        ?: throw IllegalStateException("Failed to create MediaStore download")
                    val outStream = resolver.openOutputStream(uri)
                        ?: throw IllegalStateException("Failed to open download output stream")
                    outStream.use { out ->
                        body.use { inp ->
                            val buf = ByteArray(16384)
                            while (true) {
                                val n = inp.read(buf)
                                if (n < 0) break
                                out.write(buf, 0, n)
                                totalBytes += n
                            }
                        }
                    }
                    savedUri = uri.toString()
                } else {
                    val dir = appContext.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
                        ?: appContext.filesDir
                    if (!dir.exists()) dir.mkdirs()
                    val file = File(dir, safeFilename)
                    FileOutputStream(file).use { out ->
                        body.use { inp ->
                            val buf = ByteArray(16384)
                            while (true) {
                                val n = inp.read(buf)
                                if (n < 0) break
                                out.write(buf, 0, n)
                                totalBytes += n
                            }
                        }
                    }
                    savedUri = Uri.fromFile(file).toString()
                }
                emitEvent(
                    mapOf(
                        "type" to "downloadProgress",
                        "id" to idStr,
                        "status" to "completed",
                        "downloadedBytes" to totalBytes,
                        "totalBytes" to totalBytes,
                        "filePath" to savedUri
                    )
                )
            } catch (e: Exception) {
                try { body.close() } catch (_: Exception) {}
                Log.w(TAG, "streamWebResponseDownload failed: ${e.message}")
                emitEvent(
                    mapOf(
                        "type" to "downloadProgress",
                        "id" to idStr,
                        "status" to "failed",
                        "downloadedBytes" to 0L,
                        "totalBytes" to 0L,
                        "filePath" to ""
                    )
                )
            }
        }
    }

    // --- System DownloadManager Integration (Off-UI-Thread + BroadcastReceiver) ---

    private fun ensureDownloadReceiverRegistered() {
        runOnMain {
            if (downloadReceiverRegistered || isDisposed) return@runOnMain
            try {
                val filter = IntentFilter(DownloadManager.ACTION_DOWNLOAD_COMPLETE)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    appContext.registerReceiver(downloadCompleteReceiver, filter, Context.RECEIVER_EXPORTED)
                } else {
                    @Suppress("UnspecifiedRegisterReceiverFlag")
                    appContext.registerReceiver(downloadCompleteReceiver, filter)
                }
                downloadReceiverRegistered = true
            } catch (e: Exception) {
                Log.w(TAG, "Failed to register download receiver: ${e.message}")
            }
        }
    }

    private fun unregisterDownloadReceiver() {
        if (!downloadReceiverRegistered) return
        downloadReceiverRegistered = false
        try {
            appContext.unregisterReceiver(downloadCompleteReceiver)
        } catch (_: Exception) {}
    }

    private fun sanitizeDownloadFilename(raw: String): String {
        val base = raw
            .replace('\\', '/')
            .substringAfterLast('/')
            .replace("..", "_")
            .replace(Regex("[\\x00-\\x1F<>:\"|?*]"), "_")
            .trim(' ', '.', '_')
            .take(120)
        return base.ifBlank { "download" }
    }

    private fun enqueueSystemDownload(url: String, filename: String, mimeType: String) {
        if (isDisposed) return
        val trimmedUrl = url.trim()
        if (!trimmedUrl.startsWith("https://", ignoreCase = true) &&
            !trimmedUrl.startsWith("http://", ignoreCase = true)
        ) {
            Log.w(TAG, "Blocked non-HTTP(S) download URI")
            return
        }
        val safeFilename = sanitizeDownloadFilename(filename)
        ensureDownloadReceiverRegistered()
        try {
            ioExecutor.execute {
                try {
                    val dm = appContext.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                    val req = DownloadManager.Request(Uri.parse(trimmedUrl))
                        .setTitle(safeFilename)
                        .setMimeType(mimeType)
                        .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                        .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, safeFilename)

                    val dmId = dm.enqueue(req)
                    val idStr = dmId.toString()
                    activeDownloads[dmId] = idStr

                    emitEvent(
                        mapOf(
                            "type" to "downloadStarted",
                            "id" to idStr,
                            "filename" to safeFilename,
                            "url" to trimmedUrl,
                            "mimeType" to mimeType
                        )
                    )
                    scheduleDownloadPoll(dmId, idStr, 1000L)
                } catch (e: Exception) {
                    Log.e(TAG, "enqueueSystemDownload failed: ${e.message}")
                }
            }
        } catch (_: Exception) {}
    }

    private fun cancelDownloadPoll(dmId: Long) {
        pendingDownloadPolls.remove(dmId)?.let { mainHandler.removeCallbacks(it) }
    }

    private fun scheduleDownloadPoll(dmId: Long, idStr: String, delayMs: Long) {
        if (isDisposed || !isAppInForeground || !activeDownloads.containsKey(dmId)) return
        cancelDownloadPoll(dmId)
        val runnable = object : Runnable {
            override fun run() {
                pendingDownloadPolls.remove(dmId, this)
                if (isDisposed || !isAppInForeground || !activeDownloads.containsKey(dmId)) return
                try {
                    ioExecutor.execute {
                        querySingleDownloadOffMain(dmId, idStr, scheduleNext = true)
                    }
                } catch (_: Exception) {}
            }
        }
        pendingDownloadPolls[dmId] = runnable
        mainHandler.postDelayed(runnable, delayMs)
    }

    private fun querySingleDownloadOffMain(dmId: Long, idStr: String, scheduleNext: Boolean) {
        if (isDisposed) return
        val dm = appContext.getSystemService(Context.DOWNLOAD_SERVICE) as? DownloadManager ?: return
        var cursor: Cursor? = null
        try {
            cursor = dm.query(DownloadManager.Query().setFilterById(dmId))
            if (cursor != null && cursor.moveToFirst()) {
                val statusIdx = cursor.getColumnIndex(DownloadManager.COLUMN_STATUS)
                val dlIdx = cursor.getColumnIndex(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)
                val totalIdx = cursor.getColumnIndex(DownloadManager.COLUMN_TOTAL_SIZE_BYTES)
                val uriIdx = cursor.getColumnIndex(DownloadManager.COLUMN_LOCAL_URI)

                val status = if (statusIdx >= 0) cursor.getInt(statusIdx) else DownloadManager.STATUS_RUNNING
                val downloaded = if (dlIdx >= 0) cursor.getLong(dlIdx) else 0L
                val total = if (totalIdx >= 0) cursor.getLong(totalIdx) else -1L
                val localUri = if (uriIdx >= 0) cursor.getString(uriIdx) ?: "" else ""
                val pct = if (total > 0) ((downloaded * 100) / total).toInt().coerceIn(0, 100) else 0

                when (status) {
                    DownloadManager.STATUS_SUCCESSFUL -> {
                        cancelDownloadPoll(dmId)
                        activeDownloads.remove(dmId)
                        val contentUri = try {
                            dm.getUriForDownloadedFile(dmId)?.toString() ?: localUri
                        } catch (_: Exception) {
                            localUri
                        }
                        emitEvent(
                            mapOf(
                                "type" to "downloadUpdated",
                                "id" to idStr,
                                "status" to "completed",
                                "progress" to 100,
                                "downloadedBytes" to downloaded,
                                "totalBytes" to total,
                                "filePath" to contentUri
                            )
                        )
                    }
                    DownloadManager.STATUS_FAILED -> {
                        cancelDownloadPoll(dmId)
                        activeDownloads.remove(dmId)
                        emitEvent(
                            mapOf(
                                "type" to "downloadUpdated",
                                "id" to idStr,
                                "status" to "failed",
                                "progress" to pct
                            )
                        )
                    }
                    DownloadManager.STATUS_PAUSED -> {
                        cancelDownloadPoll(dmId)
                        // Emit paused once and STOP polling immediately (ACTION_DOWNLOAD_COMPLETE
                        // and onActivityResumed handle completion/resume with zero idle wakeups).
                        emitEvent(
                            mapOf(
                                "type" to "downloadUpdated",
                                "id" to idStr,
                                "status" to "paused",
                                "progress" to pct,
                                "downloadedBytes" to downloaded,
                                "totalBytes" to total
                            )
                        )
                    }
                    DownloadManager.STATUS_PENDING -> {
                        emitEvent(
                            mapOf(
                                "type" to "downloadUpdated",
                                "id" to idStr,
                                "status" to "downloading",
                                "progress" to pct,
                                "downloadedBytes" to downloaded,
                                "totalBytes" to total
                            )
                        )
                        if (scheduleNext) {
                            scheduleDownloadPoll(dmId, idStr, 2500L)
                        }
                    }
                    else -> {
                        emitEvent(
                            mapOf(
                                "type" to "downloadUpdated",
                                "id" to idStr,
                                "status" to "downloading",
                                "progress" to pct,
                                "downloadedBytes" to downloaded,
                                "totalBytes" to total
                            )
                        )
                        if (scheduleNext) {
                            scheduleDownloadPoll(dmId, idStr, 1000L)
                        }
                    }
                }
            } else {
                cancelDownloadPoll(dmId)
                activeDownloads.remove(dmId)
                emitEvent(
                    mapOf(
                        "type" to "downloadUpdated",
                        "id" to idStr,
                        "status" to "failed",
                        "progress" to 0
                    )
                )
            }
        } catch (_: Exception) {
        } finally {
            cursor?.close()
        }
    }
}
