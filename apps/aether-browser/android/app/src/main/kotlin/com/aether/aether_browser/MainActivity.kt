package com.aether.aether_browser

import android.Manifest
import android.app.Activity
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
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintManager
import android.util.Rational
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.FileOutputStream
import java.io.InputStream

class MainActivity : FlutterActivity() {

    companion object {
        private const val ACTION_PIP_CONTROL = "com.aether.aether_browser.PIP_CONTROL"
        private const val EXTRA_PIP_CMD = "cmd"
        private const val REQ_POST_NOTIFICATIONS = 4103
        private const val REQ_WEB_PERMISSIONS = 4104
        private const val REQ_FILE_PICKER = 4105
    }

    private var engineController: GeckoEngineController? = null
    private var activeFlutterEngine: FlutterEngine? = null
    private var flutterUiDisplayListener: FlutterUiDisplayListener? = null
    private var pipReceiverRegistered = false
    private var requestedNotifPermission = false
    private var pendingFilePickerCallback: ((Array<Uri>?) -> Unit)? = null
    private var pendingWebPermissionCallback: ((Boolean) -> Unit)? = null

    // Deduplicate setPictureInPictureParams to prevent PiP window/surface flicker loops
    private var lastPipAutoEnter: Boolean? = null
    private var lastPipWidth: Int = -1
    private var lastPipHeight: Int = -1
    private var lastPipPlaying: Boolean? = null

    private val pipReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val cmd = intent?.getStringExtra(EXTRA_PIP_CMD) ?: return
            engineController?.handleMediaControl(cmd)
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

                override fun launchFilePicker(
                    mimeTypes: Array<String>,
                    allowMultiple: Boolean,
                    onResult: (Array<Uri>?) -> Unit
                ) {
                    launchSystemFilePicker(mimeTypes, allowMultiple, onResult)
                }

                override fun requestRuntimePermissions(
                    permissions: Array<String>,
                    onResult: (Boolean) -> Unit
                ) {
                    requestWebRuntimePermissions(permissions, onResult)
                }

                override fun printPdfStream(jobName: String, inputStream: InputStream): Boolean {
                    return startSystemPrintJob(jobName, inputStream)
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

    private fun requestWebRuntimePermissions(
        permissions: Array<String>,
        onResult: (Boolean) -> Unit
    ) {
        if (permissions.isEmpty()) {
            onResult(true)
            return
        }
        val missing = permissions.filter {
            checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) {
            onResult(true)
            return
        }
        pendingWebPermissionCallback?.invoke(false)
        pendingWebPermissionCallback = onResult
        try {
            requestPermissions(missing.toTypedArray(), REQ_WEB_PERMISSIONS)
        } catch (_: Exception) {
            pendingWebPermissionCallback = null
            onResult(false)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_WEB_PERMISSIONS) {
            val cb = pendingWebPermissionCallback
            pendingWebPermissionCallback = null
            val granted = grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            cb?.invoke(granted)
        }
    }

    private fun launchSystemFilePicker(
        mimeTypes: Array<String>,
        allowMultiple: Boolean,
        onResult: (Array<Uri>?) -> Unit
    ) {
        pendingFilePickerCallback?.invoke(null)
        pendingFilePickerCallback = onResult
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = if (mimeTypes.size == 1 && mimeTypes[0].contains("/")) mimeTypes[0] else "*/*"
                val validMimes = mimeTypes.filter { it.contains("/") }.toTypedArray()
                if (validMimes.size > 1) {
                    putExtra(Intent.EXTRA_MIME_TYPES, validMimes)
                }
                if (allowMultiple) {
                    putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                }
            }
            @Suppress("DEPRECATION")
            startActivityForResult(Intent.createChooser(intent, "Select file"), REQ_FILE_PICKER)
        } catch (_: Exception) {
            pendingFilePickerCallback = null
            onResult(null)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_FILE_PICKER) {
            val cb = pendingFilePickerCallback
            pendingFilePickerCallback = null
            if (resultCode != Activity.RESULT_OK || data == null) {
                cb?.invoke(null)
                return
            }
            val uris = ArrayList<Uri>()
            val clip = data.clipData
            if (clip != null && clip.itemCount > 0) {
                for (i in 0 until clip.itemCount) {
                    clip.getItemAt(i).uri?.let { uris.add(it) }
                }
            } else {
                data.data?.let { uris.add(it) }
            }
            cb?.invoke(if (uris.isEmpty()) null else uris.toTypedArray())
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun startSystemPrintJob(jobName: String, inputStream: InputStream): Boolean {
        return try {
            val pm = getSystemService(Context.PRINT_SERVICE) as? PrintManager ?: run {
                try { inputStream.close() } catch (_: Exception) {}
                return false
            }
            val pdfBytes = inputStream.use { it.readBytes() }
            if (pdfBytes.isEmpty()) return false
            val safeJob = jobName.ifBlank { "Aether Browser Document" }.take(64)
            val adapter = object : PrintDocumentAdapter() {
                override fun onLayout(
                    oldAttributes: PrintAttributes?,
                    newAttributes: PrintAttributes?,
                    cancellationSignal: CancellationSignal?,
                    callback: LayoutResultCallback?,
                    extras: Bundle?
                ) {
                    if (cancellationSignal?.isCanceled == true) {
                        callback?.onLayoutCancelled()
                        return
                    }
                    val info = PrintDocumentInfo.Builder("$safeJob.pdf")
                        .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT)
                        .setPageCount(PrintDocumentInfo.PAGE_COUNT_UNKNOWN)
                        .build()
                    callback?.onLayoutFinished(info, true)
                }

                override fun onWrite(
                    pages: Array<out PageRange>?,
                    destination: ParcelFileDescriptor?,
                    cancellationSignal: CancellationSignal?,
                    callback: WriteResultCallback?
                ) {
                    if (cancellationSignal?.isCanceled == true || destination == null) {
                        callback?.onWriteCancelled()
                        return
                    }
                    try {
                        FileOutputStream(destination.fileDescriptor).use { out ->
                            out.write(pdfBytes)
                            out.flush()
                        }
                        callback?.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                    } catch (e: Exception) {
                        callback?.onWriteFailed(e.message)
                    }
                }
            }
            pm.print(safeJob, adapter, PrintAttributes.Builder().build())
            true
        } catch (_: Exception) {
            try { inputStream.close() } catch (_: Exception) {}
            false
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
        pendingFilePickerCallback?.invoke(null)
        pendingFilePickerCallback = null
        pendingWebPermissionCallback?.invoke(false)
        pendingWebPermissionCallback = null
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
            updatePipParams(force = true)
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
        height: Int = engineController?.videoAspectHeight ?: 9,
        force: Boolean = false
    ) {
        val isPlaying = engineController?.isMediaPlaying == true
        if (!force &&
            lastPipAutoEnter == autoEnter &&
            lastPipWidth == width &&
            lastPipHeight == height &&
            lastPipPlaying == isPlaying
        ) {
            return
        }
        lastPipAutoEnter = autoEnter
        lastPipWidth = width
        lastPipHeight = height
        lastPipPlaying = isPlaying
        try {
            setPictureInPictureParams(buildPipParams(autoEnter, width, height))
        } catch (_: Exception) {}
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
