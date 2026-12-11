package com.aether.aether_browser

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private var engineController: GeckoEngineController? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val controller = GeckoEngineController(applicationContext)
        engineController = controller

        // Capture http/https URL if launched via external VIEW intent
        extractViewIntentUrl(intent)?.let { url ->
            controller.setInitialIntentUrl(url)
        }

        // Register single-surface GeckoView PlatformView
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "com.aether.browser/gecko_view",
            GeckoPlatformViewFactory(controller)
        )

        // Register MethodChannel for Dart -> GeckoView commands
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.aether.browser/engine"
        ).setMethodCallHandler(controller)

        // Register EventChannel for GeckoView -> Dart real-time events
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
            if (!data.isNullOrBlank() && (data.startsWith("http://") || data.startsWith("https://"))) {
                return data
            }
        }
        return null
    }
}
