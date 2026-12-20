package com.cadence.music.cadence

import android.app.Activity
import android.content.Intent
import android.net.Uri
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Main Flutter entry point extending AudioServiceActivity for background playback.
 * Wires up NewPipeExtractor YtDlpBridge, YouTube share intents, and native
 * ACTION_OPEN_DOCUMENT multi-audio file picking (zero broken FilePicker plugins).
 */
class MainActivity : AudioServiceActivity() {

    companion object {
        private const val REQUEST_PICK_AUDIO = 4208
    }

    private val shareChannelName = "com.cadence.music/share"
    private var ytDlpBridge: YtDlpBridge? = null
    private var audioFxEngine: AudioFxEngine? = null
    private var shareChannel: MethodChannel? = null
    private var pendingSharedText: String? = null
    private var pendingImportResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        ytDlpBridge = YtDlpBridge(
            appContext = applicationContext,
            onRequestAudioPicker = ::launchNativeAudioPicker,
        ).also {
            it.attach(flutterEngine.dartExecutor.binaryMessenger)
        }

        audioFxEngine = AudioFxEngine().also {
            it.attach(flutterEngine.dartExecutor.binaryMessenger)
        }

        shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, shareChannelName).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialSharedText" -> {
                        val value = pendingSharedText
                        pendingSharedText = null
                        result.success(value)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        extractSharedText(intent)?.let { shared ->
            pendingSharedText = shared
        }
    }

    private fun launchNativeAudioPicker(result: MethodChannel.Result) {
        // Cancel any stale pending request cleanly
        pendingImportResult?.success(emptyList<Map<String, Any?>>())
        pendingImportResult = result

        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "audio/*"
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_PICK_AUDIO)
        } catch (e: Exception) {
            pendingImportResult = null
            result.error("PICKER_ERROR", e.message ?: "Could not open file picker", null)
        }
    }

    @Deprecated("Required for Flutter AudioServiceActivity compatibility")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQUEST_PICK_AUDIO) {
            val callback = pendingImportResult
            pendingImportResult = null
            if (callback != null) {
                if (resultCode != Activity.RESULT_OK || data == null) {
                    callback.success(emptyList<Map<String, Any?>>())
                    return
                }
                val uris = mutableListOf<Uri>()
                val clip = data.clipData
                if (clip != null) {
                    for (i in 0 until clip.itemCount) {
                        clip.getItemAt(i)?.uri?.let { uris.add(it) }
                    }
                } else {
                    data.data?.let { uris.add(it) }
                }
                if (uris.isEmpty()) {
                    callback.success(emptyList<Map<String, Any?>>())
                    return
                }
                val bridge = ytDlpBridge
                if (bridge != null) {
                    bridge.handlePickedUris(uris, callback)
                } else {
                    callback.success(emptyList<Map<String, Any?>>())
                }
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        extractSharedText(intent)?.let { shared ->
            val channel = shareChannel
            if (channel != null) {
                channel.invokeMethod("onSharedText", shared)
            } else {
                pendingSharedText = shared
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        pendingImportResult?.success(emptyList<Map<String, Any?>>())
        pendingImportResult = null
        audioFxEngine?.detach()
        audioFxEngine = null
        ytDlpBridge?.detach()
        ytDlpBridge = null
        shareChannel?.setMethodCallHandler(null)
        shareChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun extractSharedText(intent: Intent?): String? {
        if (intent?.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            val text = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()
            if (!text.isNullOrEmpty()) return text
        }
        return null
    }
}
