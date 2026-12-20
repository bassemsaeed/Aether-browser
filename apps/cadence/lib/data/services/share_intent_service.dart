import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../core/constants/app_constants.dart';

/// Listens for YouTube / YouTube Music URLs shared into Cadence via Android ACTION_SEND.
class ShareIntentService {
  ShareIntentService() {
    if (!kIsWeb && Platform.isAndroid) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onSharedText' && call.arguments is String) {
          final text = (call.arguments as String).trim();
          if (text.isNotEmpty) _controller.add(text);
        }
      });
    }
  }

  static const MethodChannel _channel = MethodChannel(AppConstants.shareMethodChannel);
  final StreamController<String> _controller = StreamController<String>.broadcast();

  Stream<String> get stream => _controller.stream;

  Future<String?> consumeInitialSharedText() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final text = await _channel.invokeMethod<String>('getInitialSharedText');
      if (text != null && text.trim().isNotEmpty) return text.trim();
    } catch (_) {}
    return null;
  }

  void dispose() {
    if (!kIsWeb && Platform.isAndroid) {
      _channel.setMethodCallHandler(null);
    }
    _controller.close();
  }
}
