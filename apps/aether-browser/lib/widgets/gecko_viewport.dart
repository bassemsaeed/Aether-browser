import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Mounts a hardware-accelerated Mozilla GeckoView surface for a specific slot:
/// `'primary'`, `'secondary'` (Split View), or `'glance'` (Zen Glance).
///
/// On Android API 34+ Vulkan/HCPP devices `'primary'` and `'secondary'` use
/// `BACKEND_SURFACE_VIEW` for zero-copy compositing; older devices and `'glance'`
/// automatically fall back to `BACKEND_TEXTURE_VIEW` (TLHC).
///
/// Always keep `'primary'` mounted under a stable `GlobalKey` so Split View,
/// orientation flips, Space Lock, Start Page, and PiP transitions never destroy
/// or recreate the underlying `GeckoView` / `GeckoDisplay`.
class GeckoViewport extends StatelessWidget {
  const GeckoViewport({
    super.key,
    required this.backgroundColor,
    this.slot = 'primary',
  });

  final Color backgroundColor;
  final String slot;

  static const String viewType = 'com.aether.browser/gecko_view';

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return ColoredBox(
        color: backgroundColor,
        child: Center(
          child: Text(
            'GeckoView ($slot)',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: PlatformViewLink(
        viewType: viewType,
        surfaceFactory: (context, controller) {
          return AndroidViewSurface(
            controller: controller as AndroidViewController,
            gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
            hitTestBehavior: PlatformViewHitTestBehavior.opaque,
          );
        },
        onCreatePlatformView: (params) {
          return PlatformViewsService.initSurfaceAndroidView(
            id: params.id,
            viewType: viewType,
            layoutDirection: TextDirection.ltr,
            creationParams: <String, dynamic>{
              'slot': slot,
              'backgroundColor': backgroundColor.toARGB32(),
            },
            creationParamsCodec: const StandardMessageCodec(),
            onFocus: () => params.onFocusChanged(true),
          )
            ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
            ..create();
        },
      ),
    );
  }
}
