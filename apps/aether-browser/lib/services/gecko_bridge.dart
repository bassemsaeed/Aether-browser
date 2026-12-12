import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/browser_models.dart';

class GeckoBridge {
  GeckoBridge._();
  static final GeckoBridge instance = GeckoBridge._();

  static const MethodChannel _method = MethodChannel('com.aether.browser/engine');
  static const EventChannel _events = EventChannel('com.aether.browser/events');

  Stream<Map<Object?, Object?>>? _eventStream;

  bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Stream<Map<Object?, Object?>> get events {
    if (!isSupportedPlatform) {
      return const Stream.empty();
    }
    _eventStream ??= _events.receiveBroadcastStream().map((event) {
      if (event is Map<Object?, Object?>) {
        return event;
      }
      return const <Object?, Object?>{};
    });
    return _eventStream!;
  }

  Future<T?> _invoke<T>(String method, [Map<String, dynamic>? args]) async {
    if (!isSupportedPlatform) return null;
    try {
      return await _method.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } catch (e) {
      debugPrint('[GeckoBridge] $method failed: $e');
      return null;
    }
  }

  Future<String?> getStorageDirectory() async {
    return await _invoke<String>('getStorageDirectory');
  }

  Future<void> bootstrapEngineConfig({
    required String etpLevel,
    required bool httpsOnly,
    required String colorScheme,
    required String dohMode,
    required int viewportBgColor,
    required bool backgroundPlay,
    required bool autoPip,
    required bool autoHideChromeEnabled,
    required Map<String, dynamic> coreConfig,
  }) async {
    await _invoke('bootstrapEngineConfig', {
      'etpLevel': etpLevel,
      'httpsOnly': httpsOnly,
      'colorScheme': colorScheme,
      'darkPreferred': colorScheme != 'light',
      'dohMode': dohMode,
      'viewportBgColor': viewportBgColor,
      'backgroundPlay': backgroundPlay,
      'autoPip': autoPip,
      'autoHideChromeEnabled': autoHideChromeEnabled,
      'coreConfig': coreConfig,
    });
  }

  Future<void> setAutoHideChromeEnabled(bool enabled) async {
    await _invoke('setAutoHideChromeEnabled', {'enabled': enabled});
  }

  Future<void> switchTab({
    required String tabId,
    required String url,
    required bool isPrivate,
    required bool desktopMode,
    String? contextId,
    bool loadIfNew = true,
    bool forceLoad = false,
  }) async {
    await _invoke('switchTab', {
      'tabId': tabId,
      'url': url,
      'isPrivate': isPrivate,
      'desktopMode': desktopMode,
      'contextId': contextId,
      'loadIfNew': loadIfNew,
      'forceLoad': forceLoad,
    });
  }

  Future<bool> enterPip() async {
    final res = await _invoke<bool>('enterPip');
    return res ?? false;
  }

  Future<void> setMediaOptions({
    required bool backgroundPlay,
    required bool autoPip,
  }) async {
    await _invoke('setMediaOptions', {
      'backgroundPlay': backgroundPlay,
      'autoPip': autoPip,
    });
  }

  Future<void> youtubeCmd(String cmd, {Object? value}) async {
    await _invoke('youtubeCmd', {
      'cmd': cmd,
      'value': ?value,
    });
  }

  Future<void> attachSplitTab({
    required String tabId,
    required String url,
    required bool isPrivate,
    required bool desktopMode,
    String? contextId,
  }) async {
    await _invoke('attachSplitTab', {
      'tabId': tabId,
      'url': url,
      'isPrivate': isPrivate,
      'desktopMode': desktopMode,
      'contextId': contextId,
    });
  }

  Future<void> detachSplit() async {
    await _invoke('detachSplit');
  }

  Future<void> openGlance({
    required String url,
    required bool isPrivate,
    String? contextId,
  }) async {
    await _invoke('openGlance', {
      'url': url,
      'isPrivate': isPrivate,
      'contextId': contextId,
    });
  }

  Future<void> promoteGlance(String newTabId) async {
    await _invoke('promoteGlance', {'tabId': newTabId});
  }

  Future<void> closeGlance() async {
    await _invoke('closeGlance');
  }

  Future<void> loadUrl({required String tabId, required String url}) async {
    await _invoke('loadUrl', {'tabId': tabId, 'url': url});
  }

  Future<void> goBack(String tabId) async {
    await _invoke('goBack', {'tabId': tabId});
  }

  Future<void> goForward(String tabId) async {
    await _invoke('goForward', {'tabId': tabId});
  }

  Future<void> reload(String tabId, {bool bypassCache = false}) async {
    await _invoke('reload', {'tabId': tabId, 'bypassCache': bypassCache});
  }

  Future<void> stop(String tabId) async {
    await _invoke('stop', {'tabId': tabId});
  }

  Future<void> setDesktopMode(String tabId, bool enabled) async {
    await _invoke('setDesktopMode', {
      'tabId': tabId,
      'enabled': enabled,
      'desktopMode': enabled,
    });
  }

  Future<void> deactivatePrimary() async {
    await _invoke('deactivatePrimary');
  }

  Future<void> exitFullScreen([String? tabId]) async {
    await _invoke('exitFullScreen', tabId != null ? {'tabId': tabId} : null);
  }

  Future<void> setChromeHidden(bool hidden) async {
    await _invoke('setChromeHidden', {'hidden': hidden});
  }

  Future<void> closeExtensionPopup() async {
    await _invoke('closeExtensionPopup');
  }

  Future<void> setViewportBackgroundColor(int color) async {
    await _invoke('setViewportBackgroundColor', {'color': color});
  }

  Future<void> sleepTab(String tabId) async {
    await _invoke('sleepTab', {'tabId': tabId});
  }

  Future<void> sleepTabs(List<String> tabIds) async {
    if (tabIds.isEmpty) return;
    await _invoke('sleepTabs', {'tabIds': tabIds});
  }

  Future<void> closeTab(String tabId) async {
    await _invoke('closeTab', {'tabId': tabId});
  }

  Future<void> closeTabs(List<String> tabIds) async {
    if (tabIds.isEmpty) return;
    await _invoke('closeTabs', {'tabIds': tabIds});
  }

  Future<void> setViewportVisible(bool visible) async {
    await _invoke('setViewportVisible', {'visible': visible});
  }

  Future<void> findInPage(String tabId, String query,
      {bool backwards = false}) async {
    await _invoke('findInPage', {
      'tabId': tabId,
      'query': query,
      'backwards': backwards,
    });
  }

  Future<void> clearFind(String tabId) async {
    await _invoke('clearFind', {'tabId': tabId});
  }

  Future<void> updatePrivacySettings({
    required String etpLevel,
    required bool httpsOnly,
    required String colorScheme,
  }) async {
    await _invoke('updatePrivacySettings', {
      'etpLevel': etpLevel,
      'httpsOnly': httpsOnly,
      'colorScheme': colorScheme,
      'darkPreferred': colorScheme != 'light',
    });
  }

  Future<void> clearBrowsingData({
    bool cache = true,
    bool cookies = true,
    bool siteData = true,
  }) async {
    await _invoke('clearBrowsingData', {
      'cache': cache,
      'cookies': cookies,
      'siteData': siteData,
    });
  }

  Map<String, dynamic> buildCoreExtensionConfigPayload({
    required bool adBlockEnabled,
    required bool cosmeticAdBlock,
    required List<String> allowlistedHosts,
    required List<String> customFilterRules,
    required bool forceDarkGlobal,
    required Map<String, bool> forceDarkSites,
    required Map<String, List<String>> zappedSelectors,
    required Map<String, SiteBoost> boosts,
    required List<UserscriptRule> userscripts,
    bool youtubeAppMode = true,
    bool youtubeBackgroundPlay = true,
  }) {
    return {
      'adBlockEnabled': adBlockEnabled,
      'cosmeticAdBlock': cosmeticAdBlock,
      'allowlistedHosts': allowlistedHosts,
      'customFilterRules': customFilterRules,
      'forceDarkGlobal': forceDarkGlobal,
      'forceDarkSites': forceDarkSites,
      'zappedSelectors': zappedSelectors,
      'boosts': boosts.map((k, v) => MapEntry(k, v.toJson())),
      'userscripts': userscripts.map((u) => u.toJson()).toList(),
      'youtubeAppMode': youtubeAppMode,
      'youtubeBackgroundPlay': youtubeBackgroundPlay,
    };
  }

  Future<void> syncCoreExtensionConfig({
    required bool adBlockEnabled,
    required bool cosmeticAdBlock,
    required List<String> allowlistedHosts,
    required List<String> customFilterRules,
    required bool forceDarkGlobal,
    required Map<String, bool> forceDarkSites,
    required Map<String, List<String>> zappedSelectors,
    required Map<String, SiteBoost> boosts,
    required List<UserscriptRule> userscripts,
    bool youtubeAppMode = true,
    bool youtubeBackgroundPlay = true,
  }) async {
    await _invoke(
      'syncCoreExtensionConfig',
      buildCoreExtensionConfigPayload(
        adBlockEnabled: adBlockEnabled,
        cosmeticAdBlock: cosmeticAdBlock,
        allowlistedHosts: allowlistedHosts,
        customFilterRules: customFilterRules,
        forceDarkGlobal: forceDarkGlobal,
        forceDarkSites: forceDarkSites,
        zappedSelectors: zappedSelectors,
        boosts: boosts,
        userscripts: userscripts,
        youtubeAppMode: youtubeAppMode,
        youtubeBackgroundPlay: youtubeBackgroundPlay,
      ),
    );
  }

  Future<void> updateCoreExtensionDelta(
    String op,
    Map<String, dynamic> data,
  ) async {
    await _invoke('updateCoreExtensionDelta', {
      'op': op,
      'data': data,
    });
  }

  Future<void> toggleReaderMode({
    required String theme,
    required int fontSize,
  }) async {
    await _invoke('toggleReaderMode', {
      'theme': theme,
      'fontSize': fontSize,
    });
  }

  Future<void> toggleZapper() async {
    await _invoke('toggleZapper');
  }

  Future<void> evalJs(String code) async {
    await _invoke('evalJs', {'code': code});
  }

  Future<List<InstalledExtension>> listExtensions() async {
    final res = await _invoke<List<dynamic>>('listExtensions');
    if (res == null) return [];
    return res
        .whereType<Map>()
        .map((m) => InstalledExtension.fromMap(m))
        .toList();
  }

  Future<Map<String, dynamic>> installExtension(String xpiUrl) async {
    final res = await _invoke<Map<dynamic, dynamic>>('installExtension', {
      'url': xpiUrl,
    });
    if (res == null) {
      return {'ok': false, 'error': 'Engine unavailable'};
    }
    return Map<String, dynamic>.from(res);
  }

  Future<bool> setExtensionEnabled(String id, bool enabled) async {
    final res = await _invoke<bool>('setExtensionEnabled', {
      'id': id,
      'enabled': enabled,
    });
    return res ?? false;
  }

  Future<bool> setExtensionPrivateAllowed(String id, bool allowed) async {
    final res = await _invoke<bool>('setExtensionPrivateAllowed', {
      'id': id,
      'allowed': allowed,
    });
    return res ?? false;
  }

  Future<bool> uninstallExtension(String id) async {
    final res = await _invoke<bool>('uninstallExtension', {'id': id});
    return res ?? false;
  }

  Future<void> triggerExtensionAction(String id) async {
    await _invoke('triggerExtensionAction', {'id': id});
  }

  Future<void> respondInstallPrompt(String requestId, bool allow) async {
    await _invoke('respondInstallPrompt', {
      'requestId': requestId,
      'allow': allow,
    });
  }

  Future<void> respondJsPrompt({
    required String promptId,
    required bool confirmed,
    String? textValue,
    int? choiceIndex,
  }) async {
    await _invoke('respondJsPrompt', {
      'promptId': promptId,
      'confirmed': confirmed,
      'textValue': textValue,
      'choiceIndex': choiceIndex,
    });
  }

  Future<void> startDownload({
    required String url,
    required String filename,
    String? mimeType,
  }) async {
    await _invoke('startDownload', {
      'url': url,
      'filename': filename,
      'mimeType': mimeType ?? 'application/octet-stream',
    });
  }

  Future<void> openDownloadedFile(String filePath, String mimeType) async {
    await _invoke('openDownloadedFile', {
      'filePath': filePath,
      'mimeType': mimeType,
    });
  }

  Future<String?> getInitialIntentUrl() async {
    return await _invoke<String>('getInitialIntentUrl');
  }

  Future<void> setDohConfig(String mode) async {
    await _invoke('setDohConfig', {'mode': mode});
  }

  Future<Map<String, dynamic>> savePageAsPdf({
    required String tabId,
    required String title,
  }) async {
    final res = await _invoke<Map<dynamic, dynamic>>('savePageAsPdf', {
      'tabId': tabId,
      'title': title,
    });
    if (res == null) return {'ok': false, 'error': 'Engine unavailable'};
    return Map<String, dynamic>.from(res);
  }

  Future<bool> printPage(String tabId) async {
    final res = await _invoke<bool>('printPage', {'tabId': tabId});
    return res ?? false;
  }

  Future<void> shareText({required String title, required String text}) async {
    await _invoke('shareText', {'title': title, 'text': text});
  }

  Future<void> mediaControl(String cmd) async {
    await _invoke('mediaControl', {'cmd': cmd});
  }
}
