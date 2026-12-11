package com.aether.aether_browser

import android.app.DownloadManager
import android.content.Context
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.View
import android.webkit.URLUtil
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import org.mozilla.geckoview.AllowOrDeny
import org.mozilla.geckoview.ContentBlocking
import org.mozilla.geckoview.GeckoResult
import org.mozilla.geckoview.GeckoRuntime
import org.mozilla.geckoview.GeckoRuntimeSettings
import org.mozilla.geckoview.GeckoSession
import org.mozilla.geckoview.GeckoSessionSettings
import org.mozilla.geckoview.GeckoView
import org.mozilla.geckoview.StorageController
import org.mozilla.geckoview.WebExtension
import org.mozilla.geckoview.WebExtensionController
import org.mozilla.geckoview.WebResponse
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

class GeckoEngineController(private val appContext: Context) : MethodChannel.MethodCallHandler {

    companion object {
        private const val TAG = "AetherGecko"
        private const val CORE_EXT_ID = "aether-core@aether.browser"
        private const val CORE_EXT_URI = "resource://android/assets/aether_core_ext/"

        @Volatile
        private var sharedRuntime: GeckoRuntime? = null

        fun getOrCreateRuntime(context: Context): GeckoRuntime {
            return sharedRuntime ?: synchronized(this) {
                sharedRuntime ?: run {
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

                    val runtimeSettings = GeckoRuntimeSettings.Builder()
                        .contentBlocking(cbSettings)
                        .extensionsProcessEnabled(true)
                        .extensionsWebAPIEnabled(true)
                        .globalPrivacyControlEnabled(true)
                        .lowMemoryDetection(true)
                        .webFontsEnabled(true)
                        .aboutConfigEnabled(true)
                        .allowInsecureConnections(GeckoRuntimeSettings.HTTPS_ONLY)
                        .preferredColorScheme(GeckoRuntimeSettings.COLOR_SCHEME_DARK)
                        .consoleOutput(false)
                        .build()

                    GeckoRuntime.create(context.applicationContext, runtimeSettings).also {
                        sharedRuntime = it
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
        var lastScrollY: Int = 0
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val runtime: GeckoRuntime = getOrCreateRuntime(appContext)
    private val sessions = ConcurrentHashMap<String, ManagedSession>()
    private val geckoViews = ConcurrentHashMap<String, GeckoView>()
    private val extensionCache = ConcurrentHashMap<String, WebExtension>()
    private val extensionActions = ConcurrentHashMap<String, WebExtension.Action>()

    private val pendingInstallPrompts =
        ConcurrentHashMap<String, GeckoResult<WebExtension.PermissionPromptResponse>>()
    private val pendingJsPrompts =
        ConcurrentHashMap<String, Pair<GeckoSession.PromptDelegate.BasePrompt, GeckoResult<GeckoSession.PromptDelegate.PromptResponse>>>()

    private var activeTabId: String? = null
    private var splitTabId: String? = null
    private var glanceSession: ManagedSession? = null
    private var eventSink: EventChannel.EventSink? = null
    private var coreExtensionPort: WebExtension.Port? = null
    private var latestCoreConfig: JSONObject? = null
    private var initialIntentUrl: String? = null
    private var isViewportVisible: Boolean = true

    init {
        setupExtensionController()
        installCoreBuiltInExtension()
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
        mainHandler.post {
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
        mainHandler.post {
            if (geckoViews[slot] === view) {
                view.releaseSession()
                geckoViews.remove(slot)
            }
        }
    }

    private fun attachSessionToSlot(slot: String, session: GeckoSession) {
        val view = geckoViews[slot] ?: return
        if (view.session === session) return
        // Detach this session from any other slot first so GeckoDisplay never conflicts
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
            runtime.webExtensionController.setTabActive(session, true)
        }
    }

    private fun emitEvent(payload: Map<String, Any?>) {
        mainHandler.post {
            try {
                eventSink?.success(payload)
            } catch (e: Exception) {
                Log.w(TAG, "emitEvent failed: ${e.message}")
            }
        }
    }

    // --- Built-in First-Party Extension (uBlock-class Blocker, Zapper, Boosts, Force Dark, Reader) ---

    private fun installCoreBuiltInExtension() {
        runtime.webExtensionController
            .ensureBuiltIn(CORE_EXT_URI, CORE_EXT_ID)
            .accept(
                { ext ->
                    if (ext != null) {
                        ext.setMessageDelegate(
                            object : WebExtension.MessageDelegate {
                                override fun onConnect(port: WebExtension.Port) {
                                    coreExtensionPort = port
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
                                            }
                                        }
                                    })
                                    latestCoreConfig?.let { cfg ->
                                        port.postMessage(cfg)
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
                latestCoreConfig?.let { coreExtensionPort?.postMessage(it) }
            }
            "adBlocked" -> {
                val blockedHost = message.optString("host")
                if (blockedHost.isNotEmpty()) {
                    emitEvent(
                        mapOf(
                            "type" to "contentBlocked",
                            "tabId" to (activeTabId ?: ""),
                            "uri" to "https://$blockedHost/"
                        )
                    )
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

    // --- Real Firefox WebExtensions Controller ---

    private fun setupExtensionController() {
        val controller = runtime.webExtensionController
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
                val popupSession = GeckoSession()
                popupSession.open(runtime)
                attachSessionToSlot("primary", popupSession)
                return GeckoResult.fromValue(popupSession)
            }

            override fun onTogglePopup(
                extension: WebExtension,
                action: WebExtension.Action
            ): GeckoResult<GeckoSession> {
                return onOpenPopup(extension, action)
            }
        })
    }

    // --- MethodChannel Dispatcher ---

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "switchTab" -> {
                val tabId = call.argument<String>("tabId") ?: return result.success(null)
                val url = call.argument<String>("url") ?: ""
                val isPrivate = call.argument<Boolean>("isPrivate") ?: false
                val desktopMode = call.argument<Boolean>("desktopMode") ?: false
                val contextId = call.argument<String>("contextId")
                val loadIfNew = call.argument<Boolean>("loadIfNew") ?: true
                switchTab(tabId, url, isPrivate, desktopMode, contextId, loadIfNew)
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
                    if (managed?.session != null) {
                        managed.lastUrl = url
                        managed.session?.loadUri(url)
                    } else {
                        switchTab(
                            tabId,
                            url,
                            managed?.isPrivate ?: false,
                            managed?.desktopMode ?: false,
                            managed?.contextId,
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
                val enabled = call.argument<Boolean>("enabled") ?: false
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
                mainHandler.post {
                    val vis = if (visible) View.VISIBLE else View.INVISIBLE
                    geckoViews["primary"]?.visibility = vis
                    geckoViews["secondary"]?.visibility = vis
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
                val darkPreferred = call.argument<Boolean>("darkPreferred") ?: true

                val cb = runtime.settings.contentBlocking
                when (etp) {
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
                runtime.settings.allowInsecureConnections =
                    if (httpsOnly) GeckoRuntimeSettings.HTTPS_ONLY
                    else GeckoRuntimeSettings.ALLOW_ALL
                runtime.settings.preferredColorScheme =
                    if (darkPreferred) GeckoRuntimeSettings.COLOR_SCHEME_DARK
                    else GeckoRuntimeSettings.COLOR_SCHEME_LIGHT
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
                    runtime.storageController.clearData(flags).accept(
                        { result.success(null) },
                        { result.success(null) }
                    )
                } else {
                    result.success(null)
                }
            }

            "syncCoreExtensionConfig" -> {
                val json = JSONObject().apply {
                    put("type", "updateConfig")
                    put("adBlockEnabled", call.argument<Boolean>("adBlockEnabled") ?: true)
                    put("cosmeticAdBlock", call.argument<Boolean>("cosmeticAdBlock") ?: true)
                    put("forceDarkGlobal", call.argument<Boolean>("forceDarkGlobal") ?: false)

                    val allowlist = call.argument<List<String>>("allowlistedHosts") ?: emptyList()
                    put("allowlistedHosts", JSONArray(allowlist))

                    val customRules = call.argument<List<String>>("customFilterRules") ?: emptyList()
                    put("customFilterRules", JSONArray(customRules))

                    val siteMap = call.argument<Map<String, Any?>>("forceDarkSites") ?: emptyMap()
                    val siteJson = JSONObject()
                    for ((k, v) in siteMap) {
                        siteJson.put(k, v == true)
                    }
                    put("forceDarkSites", siteJson)

                    val zappedMap = call.argument<Map<String, List<String>>>("zappedSelectors") ?: emptyMap()
                    val zappedJson = JSONObject()
                    for ((k, v) in zappedMap) {
                        zappedJson.put(k, JSONArray(v))
                    }
                    put("zappedSelectors", zappedJson)

                    val boostsMap = call.argument<Map<String, Map<String, Any?>>>("boosts") ?: emptyMap()
                    val boostsJson = JSONObject()
                    for ((host, cfg) in boostsMap) {
                        val bObj = JSONObject()
                        for ((bk, bv) in cfg) {
                            bObj.put(bk, bv)
                        }
                        boostsJson.put(host, bObj)
                    }
                    put("boosts", boostsJson)

                    val scripts = call.argument<List<Map<String, Any?>>>("userscripts") ?: emptyList()
                    val scriptsArr = JSONArray()
                    for (s in scripts) {
                        val obj = JSONObject()
                        for ((k, v) in s) {
                            obj.put(k, v)
                        }
                        scriptsArr.put(obj)
                    }
                    put("userscripts", scriptsArr)
                }
                latestCoreConfig = json
                coreExtensionPort?.postMessage(json)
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
                runtime.webExtensionController.list().accept(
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
                        mainHandler.post { result.success(items) }
                    },
                    { err ->
                        Log.w(TAG, "listExtensions error: ${err?.message}")
                        mainHandler.post { result.success(emptyList<Map<String, Any?>>()) }
                    }
                )
            }

            "installExtension" -> {
                val url = call.argument<String>("url") ?: ""
                if (url.isEmpty()) {
                    result.success(mapOf("ok" to false, "error" to "Empty extension URL"))
                    return
                }
                runtime.webExtensionController
                    .install(url, WebExtensionController.INSTALLATION_METHOD_MANAGER)
                    .accept(
                        { ext ->
                            if (ext != null) {
                                registerExtensionDelegates(ext)
                                mainHandler.post {
                                    result.success(
                                        mapOf(
                                            "ok" to true,
                                            "id" to ext.id,
                                            "name" to (ext.metaData.name ?: ext.id)
                                        )
                                    )
                                }
                            } else {
                                mainHandler.post {
                                    result.success(mapOf("ok" to false, "error" to "Install cancelled"))
                                }
                            }
                        },
                        { err ->
                            mainHandler.post {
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
                val op = if (enabled) {
                    runtime.webExtensionController.enable(ext, WebExtensionController.EnableSource.USER)
                } else {
                    runtime.webExtensionController.disable(ext, WebExtensionController.EnableSource.USER)
                }
                op.accept(
                    { updated ->
                        if (updated != null) extensionCache[updated.id] = updated
                        mainHandler.post { result.success(true) }
                    },
                    { mainHandler.post { result.success(false) } }
                )
            }

            "setExtensionPrivateAllowed" -> {
                val id = call.argument<String>("id") ?: ""
                val allowed = call.argument<Boolean>("allowed") ?: false
                val ext = extensionCache[id] ?: return result.success(false)
                runtime.webExtensionController.setAllowedInPrivateBrowsing(ext, allowed).accept(
                    { updated ->
                        if (updated != null) extensionCache[updated.id] = updated
                        mainHandler.post { result.success(true) }
                    },
                    { mainHandler.post { result.success(false) } }
                )
            }

            "uninstallExtension" -> {
                val id = call.argument<String>("id") ?: ""
                val ext = extensionCache[id] ?: return result.success(false)
                runtime.webExtensionController.uninstall(ext).accept(
                    {
                        extensionCache.remove(id)
                        extensionActions.remove(id)
                        mainHandler.post { result.success(true) }
                    },
                    { mainHandler.post { result.success(false) } }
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
                            if (confirmed) prompt.confirm(0) else prompt.dismiss()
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
                val path = call.argument<String>("filePath") ?: ""
                val mimeType = call.argument<String>("mimeType") ?: "*/*"
                if (path.isNotEmpty()) {
                    try {
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(Uri.parse(path), mimeType)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        appContext.startActivity(intent)
                    } catch (e: Exception) {
                        Log.w(TAG, "Cannot open downloaded file: ${e.message}")
                    }
                }
                result.success(null)
            }

            "getInitialIntentUrl" -> {
                val url = initialIntentUrl
                initialIntentUrl = null
                result.success(url)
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
        loadIfNew: Boolean
    ) {
        activeTabId?.let { prevId ->
            if (prevId != tabId && prevId != splitTabId) {
                sessions[prevId]?.session?.let { prev ->
                    prev.setActive(false)
                    prev.setFocused(false)
                    prev.setPriorityHint(GeckoSession.PRIORITY_DEFAULT)
                    runtime.webExtensionController.setTabActive(prev, false)
                }
            }
        }

        activeTabId = tabId
        val managed = getOrCreateManagedSession(tabId, url, isPrivate, desktopMode, contextId)
        val createdFresh = ensureSessionOpen(managed)
        val session = managed.session!!
        attachSessionToSlot("primary", session)

        if (createdFresh) {
            val saved = managed.savedState
            if (saved != null) {
                session.restoreState(saved)
            } else if (loadIfNew && url.isNotEmpty() && !url.startsWith("aether://")) {
                managed.lastUrl = url
                session.loadUri(url)
            }
        } else if (loadIfNew && url.isNotEmpty() && !url.startsWith("aether://") && managed.lastUrl.isEmpty()) {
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
        splitTabId = tabId
        val managed = getOrCreateManagedSession(tabId, url, isPrivate, desktopMode, contextId)
        val createdFresh = ensureSessionOpen(managed)
        val session = managed.session!!
        attachSessionToSlot("secondary", session)

        if (createdFresh) {
            val saved = managed.savedState
            if (saved != null) {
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
        mainHandler.post { geckoViews["secondary"]?.releaseSession() }
        if (prevSplit != null && prevSplit != activeTabId) {
            sessions[prevSplit]?.session?.let { s ->
                s.setActive(false)
                s.setPriorityHint(GeckoSession.PRIORITY_DEFAULT)
            }
        }
    }

    private fun openGlance(url: String, isPrivate: Boolean, contextId: String?) {
        closeGlance()
        val managed = ManagedSession(
            tabId = "__glance__",
            session = null,
            isPrivate = isPrivate,
            desktopMode = false,
            contextId = contextId,
            lastUrl = url
        )
        val session = createConfiguredSession(managed)
        session.open(runtime)
        managed.session = session
        glanceSession = managed
        attachSessionToSlot("glance", session)
        session.loadUri(url)
    }

    private fun promoteGlanceToTab(newTabId: String) {
        val g = glanceSession ?: return
        glanceSession = null
        mainHandler.post { geckoViews["glance"]?.releaseSession() }
        val promoted = g.copy(tabId = newTabId)
        sessions[newTabId] = promoted
        activeTabId = newTabId
        promoted.session?.let { s ->
            // Re-bind delegates with the real tabId
            attachDelegates(s, promoted)
            attachSessionToSlot("primary", s)
        }
    }

    private fun closeGlance() {
        val g = glanceSession ?: return
        glanceSession = null
        mainHandler.post { geckoViews["glance"]?.releaseSession() }
        try {
            g.session?.close()
        } catch (_: Exception) {}
        g.session = null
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

    private fun ensureSessionOpen(managed: ManagedSession): Boolean {
        if (managed.session == null || !managed.session!!.isOpen) {
            val s = createConfiguredSession(managed)
            s.open(runtime)
            managed.session = s
            return true
        }
        return false
    }

    private fun sleepTab(tabId: String) {
        if (tabId == activeTabId || tabId == splitTabId) return
        val managed = sessions[tabId] ?: return
        val s = managed.session ?: return
        try {
            s.flushSessionState()
            s.setActive(false)
            s.close()
        } catch (e: Exception) {
            Log.w(TAG, "sleepTab error: ${e.message}")
        }
        managed.session = null
    }

    private fun closeTab(tabId: String) {
        val managed = sessions.remove(tabId) ?: return
        if (activeTabId == tabId) {
            mainHandler.post { geckoViews["primary"]?.releaseSession() }
            activeTabId = null
        }
        if (splitTabId == tabId) {
            mainHandler.post { geckoViews["secondary"]?.releaseSession() }
            splitTabId = null
        }
        try {
            managed.session?.close()
        } catch (_: Exception) {}
        managed.session = null
        managed.savedState = null
    }

    private fun createConfiguredSession(managed: ManagedSession): GeckoSession {
        val builder = GeckoSessionSettings.Builder()
            .usePrivateMode(managed.isPrivate)
            .useTrackingProtection(true)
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

    private fun attachDelegates(session: GeckoSession, managed: ManagedSession) {
        val tabId = managed.tabId

        session.navigationDelegate = object : GeckoSession.NavigationDelegate {
            override fun onLocationChange(
                session: GeckoSession,
                url: String?,
                perms: MutableList<GeckoSession.PermissionDelegate.ContentPermission>,
                hasUserGesture: Boolean
            ) {
                if (!url.isNullOrEmpty()) {
                    managed.lastUrl = url
                    emitEvent(mapOf("type" to "locationChange", "tabId" to tabId, "url" to url))
                }
            }

            override fun onCanGoBack(session: GeckoSession, canGoBack: Boolean) {
                emitEvent(mapOf("type" to "navigationState", "tabId" to tabId, "canGoBack" to canGoBack))
            }

            override fun onCanGoForward(session: GeckoSession, canGoForward: Boolean) {
                emitEvent(mapOf("type" to "navigationState", "tabId" to tabId, "canGoForward" to canGoForward))
            }

            override fun onLoadRequest(
                session: GeckoSession,
                request: GeckoSession.NavigationDelegate.LoadRequest
            ): GeckoResult<AllowOrDeny> {
                val uri = request.uri
                if (uri.lowercase().endsWith(".xpi") ||
                    (uri.contains("addons.mozilla.org") && uri.contains("/downloads/file/") && uri.contains(".xpi"))
                ) {
                    emitEvent(mapOf("type" to "xpiDetected", "url" to uri))
                    return GeckoResult.fromValue(AllowOrDeny.DENY)
                }
                return GeckoResult.fromValue(AllowOrDeny.ALLOW)
            }

            override fun onNewSession(
                session: GeckoSession,
                uri: String
            ): GeckoResult<GeckoSession> {
                emitEvent(
                    mapOf(
                        "type" to "newTabRequest",
                        "url" to uri,
                        "openerTabId" to tabId
                    )
                )
                return GeckoResult.fromValue(null)
            }
        }

        session.progressDelegate = object : GeckoSession.ProgressDelegate {
            override fun onPageStart(session: GeckoSession, url: String) {
                emitEvent(mapOf("type" to "pageStart", "tabId" to tabId, "url" to url))
            }

            override fun onPageStop(session: GeckoSession, success: Boolean) {
                emitEvent(mapOf("type" to "pageStop", "tabId" to tabId, "success" to success))
            }

            override fun onProgressChange(session: GeckoSession, progress: Int) {
                emitEvent(mapOf("type" to "progressChange", "tabId" to tabId, "progress" to progress))
            }

            override fun onSecurityChange(
                session: GeckoSession,
                securityInfo: GeckoSession.ProgressDelegate.SecurityInformation
            ) {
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
                managed.savedState = sessionState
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
                if (filename.lowercase().endsWith(".xpi")) {
                    emitEvent(mapOf("type" to "xpiDetected", "url" to uri))
                } else {
                    enqueueSystemDownload(uri, filename, mime)
                }
            }
        }

        session.contentBlockingDelegate = object : ContentBlocking.Delegate {
            override fun onContentBlocked(
                session: GeckoSession,
                event: ContentBlocking.BlockEvent
            ) {
                emitEvent(
                    mapOf(
                        "type" to "contentBlocked",
                        "tabId" to tabId,
                        "uri" to event.uri
                    )
                )
            }
        }

        session.scrollDelegate = object : GeckoSession.ScrollDelegate {
            override fun onScrollChanged(session: GeckoSession, scrollX: Int, scrollY: Int) {
                if (tabId == "__glance__") return
                val dy = scrollY - managed.lastScrollY
                managed.lastScrollY = scrollY
                if (kotlin.math.abs(dy) > 12) {
                    emitEvent(mapOf("type" to "scrollChanged", "tabId" to tabId, "dy" to dy))
                }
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
        }
    }

    // --- System DownloadManager Integration ---

    private fun enqueueSystemDownload(url: String, filename: String, mimeType: String) {
        try {
            val dm = appContext.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            val req = DownloadManager.Request(Uri.parse(url))
                .setTitle(filename)
                .setMimeType(mimeType)
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, filename)

            val dmId = dm.enqueue(req)
            val idStr = dmId.toString()

            emitEvent(
                mapOf(
                    "type" to "downloadStarted",
                    "id" to idStr,
                    "filename" to filename,
                    "url" to url,
                    "mimeType" to mimeType
                )
            )
            pollDownloadProgress(dm, dmId, idStr)
        } catch (e: Exception) {
            Log.e(TAG, "enqueueSystemDownload failed: ${e.message}")
        }
    }

    private fun pollDownloadProgress(dm: DownloadManager, dmId: Long, idStr: String) {
        mainHandler.postDelayed({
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
                            emitEvent(
                                mapOf(
                                    "type" to "downloadUpdated",
                                    "id" to idStr,
                                    "status" to "completed",
                                    "progress" to 100,
                                    "downloadedBytes" to downloaded,
                                    "totalBytes" to total,
                                    "filePath" to localUri
                                )
                            )
                        }
                        DownloadManager.STATUS_FAILED -> {
                            emitEvent(
                                mapOf(
                                    "type" to "downloadUpdated",
                                    "id" to idStr,
                                    "status" to "failed",
                                    "progress" to pct
                                )
                            )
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
                            pollDownloadProgress(dm, dmId, idStr)
                        }
                    }
                }
            } catch (_: Exception) {
            } finally {
                cursor?.close()
            }
        }, 700)
    }
}
