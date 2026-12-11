package com.aether.aether_browser

import android.content.Context
import android.graphics.Color
import android.view.View
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.mozilla.geckoview.GeckoView

class GeckoPlatformViewFactory(
    private val engineController: GeckoEngineController
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val creationParams = args as? Map<*, *>
        val slot = (creationParams?.get("slot") as? String) ?: "primary"
        val bgColor = (creationParams?.get("backgroundColor") as? Number)?.toInt()
            ?: Color.parseColor("#0D0F14")
        return GeckoPlatformView(context, engineController, slot, bgColor)
    }
}

class GeckoPlatformView(
    context: Context,
    private val engineController: GeckoEngineController,
    private val slot: String,
    bgColor: Int
) : PlatformView {

    private val geckoView: GeckoView = GeckoView(context).apply {
        // TextureView is required inside Flutter's PlatformViewsService.initSurfaceAndroidView (TLHC):
        // SurfaceView cannot render onto a TLHC Canvas and displays solid black on API 34+ when HCPP
        // is not active in the Flutter engine.
        setViewBackend(GeckoView.BACKEND_TEXTURE_VIEW)
        coverUntilFirstPaint(bgColor)
        setBackgroundColor(bgColor)
    }

    init {
        engineController.attachGeckoView(slot, geckoView)
    }

    override fun getView(): View = geckoView

    override fun dispose() {
        engineController.detachGeckoView(slot, geckoView)
    }
}
