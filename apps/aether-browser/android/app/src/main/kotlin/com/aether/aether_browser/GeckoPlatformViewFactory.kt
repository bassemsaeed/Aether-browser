package com.aether.aether_browser

import android.content.Context
import android.graphics.Color
import android.os.Build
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
        // On Android 14+ (API 34+) with Flutter HCPP enabled, SurfaceView gives direct HWC scanout
        // (zero TextureView double-copy + hardware video overlay in PiP) for primary/secondary panes.
        // Keep TextureView on API < 34 (avoids legacy HC thread merging) and on floating "glance".
        val backend = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE && slot != "glance") {
            GeckoView.BACKEND_SURFACE_VIEW
        } else {
            GeckoView.BACKEND_TEXTURE_VIEW
        }
        setViewBackend(backend)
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
