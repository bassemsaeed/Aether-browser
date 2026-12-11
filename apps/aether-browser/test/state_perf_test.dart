import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aether_browser/models/browser_models.dart';
import 'package:aether_browser/state/browser_controller.dart';

void main() {
  final List<MethodCall> recordedCalls = <MethodCall>[];

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    recordedCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.aether.browser/events'),
      (call) async => null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.aether.browser/engine'),
      (call) async {
        recordedCalls.add(call);
        if (call.method == 'savePageAsPdf') {
          return {
            'ok': true,
            'filename': 'doc.pdf',
            'uri': 'content://downloads/public_downloads/99',
          };
        }
        return null;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.aether.browser/events'),
      null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.aether.browser/engine'),
      null,
    );
  });

  group('BrowserTab memoization & structural equality', () {
    test('memoizes displayHost, isYouTube, monogram and supports Unicode', () {
      final home = BrowserTab(
        id: 't1',
        spaceId: 's1',
        lastActiveAt: 100,
      );
      expect(home.isHomePage, isTrue);
      expect(home.displayHost, 'Start Page');
      expect(home.isYouTube, isFalse);
      expect(home.monogram, 'A');

      final yt = BrowserTab(
        id: 't2',
        spaceId: 's1',
        url: 'https://www.youtube.com/watch?v=123',
        title: '🚀 Rocket Launch',
        lastActiveAt: 200,
      );
      expect(yt.isHomePage, isFalse);
      expect(yt.isYouTube, isTrue);
      expect(yt.displayHost, 'youtube.com');
      expect(yt.monogram, '🚀');

      final copy = yt.copyWith();
      expect(yt == copy, isTrue);
      expect(yt.hashCode, copy.hashCode);
      expect(yt.structuralEquals(copy), isTrue);

      final changed = yt.copyWith(isLoading: true);
      expect(yt == changed, isFalse);
      expect(yt.structuralEquals(changed), isFalse);
    });
  });

  group('Cold-Start Bootstrap & Batched/Delta IPC', () {
    test('init sends 1 bootstrapEngineConfig and skips listExtensions', () async {
      final ctrl = BrowserController(observeLifecycle: false);
      await ctrl.init();

      final bootstrapCalls =
          recordedCalls.where((c) => c.method == 'bootstrapEngineConfig');
      expect(bootstrapCalls.length, 1);
      final args = bootstrapCalls.first.arguments as Map;
      expect(args['etpLevel'], 'strict');
      expect(args['dohMode'], 'cloudflare');
      expect(args['autoHideChromeEnabled'], isFalse);
      expect(args['coreConfig'], isA<Map>());

      // Must NOT block cold start with listExtensions or legacy 5-call waterfall
      expect(recordedCalls.any((c) => c.method == 'listExtensions'), isFalse);
      expect(
        recordedCalls.any((c) => c.method == 'updatePrivacySettings'),
        isFalse,
      );
      expect(recordedCalls.any((c) => c.method == 'setDohConfig'), isFalse);
      expect(
        recordedCalls.any((c) => c.method == 'syncCoreExtensionConfig'),
        isFalse,
      );

      ctrl.dispose();
    });

    test('single-site mutations use updateCoreExtensionDelta & autoHide sync',
        () async {
      final ctrl = BrowserController(observeLifecycle: false);
      await ctrl.init();
      await ctrl.navigateCurrentTab('https://example.com/article');

      recordedCalls.clear();
      await ctrl.toggleForceDarkForCurrentSite();
      expect(
        recordedCalls.any((c) =>
            c.method == 'updateCoreExtensionDelta' &&
            (c.arguments as Map)['op'] == 'setForceDarkSite'),
        isTrue,
      );
      expect(
        recordedCalls.any((c) => c.method == 'syncCoreExtensionConfig'),
        isFalse,
      );

      recordedCalls.clear();
      await ctrl.adjustCurrentSiteZoom(10);
      expect(
        recordedCalls.any((c) =>
            c.method == 'updateCoreExtensionDelta' &&
            (c.arguments as Map)['op'] == 'setSiteBoost'),
        isTrue,
      );

      recordedCalls.clear();
      await ctrl.toggleAdBlockerForSite('https://example.com/article');
      expect(
        recordedCalls.any((c) =>
            c.method == 'updateCoreExtensionDelta' &&
            (c.arguments as Map)['op'] == 'setAllowlistedHosts'),
        isTrue,
      );

      recordedCalls.clear();
      await ctrl.updateSettings(
        ctrl.settings.copyWith(autoHideBottomBar: true),
      );
      expect(
        recordedCalls.any((c) =>
            c.method == 'setAutoHideChromeEnabled' &&
            (c.arguments as Map)['enabled'] == true),
        isTrue,
      );

      // PDF export falls back cleanly to Kotlin 'uri' field when 'filePath' absent
      final ok = await ctrl.saveCurrentPageAsPdf();
      expect(ok, isTrue);
      expect(ctrl.downloads.first.filePath,
          'content://downloads/public_downloads/99');

      ctrl.dispose();
    });

    test('batch operations use closeTabs and sleepTabs single IPCs', () async {
      final ctrl = BrowserController(observeLifecycle: false);
      await ctrl.init();
      await ctrl.openUrlInNewTab('https://one.example.com');
      await ctrl.openUrlInNewTab('https://two.example.com');
      await ctrl.openUrlInNewTab('https://three.example.com');

      recordedCalls.clear();
      final slept = await ctrl.sleepInactiveTabs();
      expect(slept, greaterThanOrEqualTo(2));
      expect(
        recordedCalls.where((c) => c.method == 'sleepTabs').length,
        1,
      );
      expect(recordedCalls.any((c) => c.method == 'sleepTab'), isFalse);

      recordedCalls.clear();
      final swept = await ctrl.sweepUnpinnedTabs();
      expect(swept, greaterThanOrEqualTo(2));
      expect(
        recordedCalls.where((c) => c.method == 'closeTabs').length,
        1,
      );
      expect(recordedCalls.any((c) => c.method == 'closeTab'), isFalse);

      ctrl.dispose();
    });
  });

  group('Scoped ValueNotifiers & Write-Amplification Elimination', () {
    test('transient events, split ratio, chromeVisibility, glance, media, alerts do not spam root notifyListeners',
        () async {
      final ctrl = BrowserController(observeLifecycle: false);
      await ctrl.init();
      final bgTab = await ctrl.openUrlInNewTab('https://bg.example.com');
      final fgTab = await ctrl.openUrlInNewTab('https://fg.example.com');
      await ctrl.flushPersistence();

      int rootNotifies = 0;
      int chromeNotifies = 0;
      int splitNotifies = 0;
      int barNotifies = 0;
      int glanceNotifies = 0;
      int mediaNotifies = 0;
      int alertNotifies = 0;
      int dlNotifies = 0;

      ctrl.addListener(() => rootNotifies++);
      ctrl.activeTabChromeNotifier.addListener(() => chromeNotifies++);
      ctrl.splitRatioNotifier.addListener(() => splitNotifies++);
      ctrl.bottomBarHiddenNotifier.addListener(() => barNotifies++);
      ctrl.glanceNotifier.addListener(() => glanceNotifies++);
      ctrl.mediaNotifier.addListener(() => mediaNotifies++);
      ctrl.alertsVersionNotifier.addListener(() => alertNotifies++);
      ctrl.downloadsVersionNotifier.addListener(() => dlNotifies++);

      // 1. Background tab transient events: ZERO root notifies, ZERO chrome notifies, ZERO dirty flags!
      ctrl.handleNativeEventForTest({
        'type': 'pageStart',
        'tabId': bgTab.id,
      });
      ctrl.handleNativeEventForTest({
        'type': 'navigationState',
        'tabId': bgTab.id,
        'canGoBack': true,
        'canGoForward': false,
      });
      ctrl.handleNativeEventForTest({
        'type': 'securityChange',
        'tabId': bgTab.id,
        'isSecure': true,
      });
      expect(rootNotifies, 0);
      expect(chromeNotifies, 0);
      expect(ctrl.hasDirtyBoot, isFalse);

      // 2. Active tab transient events: update chromeNotifier ONLY (not root!), no dirty flags!
      ctrl.handleNativeEventForTest({
        'type': 'navigationState',
        'tabId': fgTab.id,
        'canGoBack': true,
      });
      expect(chromeNotifies, 1);
      expect(rootNotifies, 0);
      expect(ctrl.hasDirtyBoot, isFalse);

      // Duplicate identical navigationState fires ZERO chrome notifies!
      ctrl.handleNativeEventForTest({
        'type': 'navigationState',
        'tabId': fgTab.id,
        'canGoBack': true,
      });
      expect(chromeNotifies, 1);

      // 3. Split ratio drag updates splitRatioNotifier ONLY
      ctrl.updateSplitRatio(0.62);
      expect(splitNotifies, 1);
      expect(ctrl.splitRatio, 0.62);
      expect(rootNotifies, 0);

      // 4. chromeVisibility updates bottomBarHiddenNotifier ONLY
      await ctrl.updateSettings(ctrl.settings.copyWith(autoHideBottomBar: true));
      rootNotifies = 0;
      ctrl.handleNativeEventForTest({
        'type': 'chromeVisibility',
        'hidden': true,
      });
      expect(barNotifies, 1);
      expect(ctrl.bottomBarHidden, isTrue);
      expect(rootNotifies, 0);

      // 5. Glance open/events/close update glanceNotifier ONLY
      await ctrl.openGlance('https://mozilla.org', title: 'Mozilla');
      ctrl.handleNativeEventForTest({
        'type': 'progressChange',
        'tabId': '__glance__',
        'progress': 65,
      });
      await ctrl.closeGlance();
      expect(glanceNotifies, 3);
      expect(rootNotifies, 0);

      // 6. Media state updates mediaNotifier ONLY
      ctrl.handleNativeEventForTest({
        'type': 'mediaState',
        'tabId': bgTab.id,
        'playing': true,
        'title': 'Lo-Fi Beats',
        'artist': 'Aether FM',
      });
      expect(mediaNotifies, 1);
      expect(ctrl.mediaNotifier.value.isBackground, isTrue);
      expect(ctrl.mediaNotifier.value.artist, 'Aether FM');
      expect(rootNotifies, 0);

      // 7. Alerts bump alertsVersionNotifier ONLY
      ctrl.handleNativeEventForTest({
        'type': 'jsPrompt',
        'promptId': 'p1',
        'promptType': 'alert',
        'title': 'Notice',
        'message': 'Hello',
      });
      expect(alertNotifies, 1);
      expect(rootNotifies, 0);

      // 8. contentBlockedBatch updates blockedCountNotifier without root notify
      ctrl.handleNativeEventForTest({
        'type': 'contentBlockedBatch',
        'tabId': fgTab.id,
        'count': 5,
        'hosts': ['ads.example.com', 'tracker.example.com'],
      });
      expect(ctrl.blockedCountNotifier.value, 5);
      expect(ctrl.totalTrackersBlocked, 5);
      expect(rootNotifies, 0);

      // 9. downloadUpdated progress tick bumps downloadsVersionNotifier ONLY (no persist / no root notify)
      ctrl.handleNativeEventForTest({
        'type': 'downloadStarted',
        'id': 'dl_1',
        'filename': 'big.zip',
        'url': 'https://example.com/big.zip',
        'totalBytes': 1000,
      });
      await ctrl.flushPersistence();
      rootNotifies = 0;
      dlNotifies = 0;

      ctrl.handleNativeEventForTest({
        'type': 'downloadUpdated',
        'id': 'dl_1',
        'status': 'downloading',
        'progress': 42,
        'downloadedBytes': 420,
      });
      expect(dlNotifies, 1);
      expect(rootNotifies, 0);
      expect(ctrl.hasDirtyLibrary, isFalse);

      // Terminal status transition dirties library slice
      ctrl.handleNativeEventForTest({
        'type': 'downloadUpdated',
        'id': 'dl_1',
        'status': 'completed',
        'progress': 100,
        'downloadedBytes': 1000,
      });
      expect(dlNotifies, 2);
      expect(ctrl.hasDirtyLibrary, isTrue);

      ctrl.dispose();
    });
  });

  group('Per-Slice Atomic File Persistence & Legacy Migration', () {
    test('migrates legacy SharedPreferences blob into 4 atomic JSON slices with zero data loss',
        () async {
      final tempDir = Directory.systemTemp.createTempSync('aether_persist_test_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final legacyPayload = {
        'spaces': [
          const BrowserSpace(
            id: 'space_personal',
            name: 'Personal',
            iconKey: 'compass',
            colorValue: 0xFF8C9EFF,
          ).toJson(),
        ],
        'folders': <Map<String, dynamic>>[],
        'tabs': [
          BrowserTab(
            id: 'tab_legacy',
            spaceId: 'space_personal',
            url: 'https://flutter.dev',
            title: 'Flutter',
            lastActiveAt: 1000,
          ).toJson(),
        ],
        'speedDials': <Map<String, dynamic>>[],
        'bookmarks': [
          BookmarkItem(
            id: 'bm_1',
            title: 'Dart',
            url: 'https://dart.dev',
            createdAt: 1000,
          ).toJson(),
        ],
        'history': [
          HistoryEntry(
            id: 'h_1',
            title: 'Flutter',
            url: 'https://flutter.dev',
            visitedAt: 1000,
            visitCount: 3,
          ).toJson(),
        ],
        'downloads': [
          const DownloadItem(
            id: 'dl_old',
            filename: 'interrupted.bin',
            url: 'https://example.com/interrupted.bin',
            status: 'downloading',
            startedAt: 1000,
          ).toJson(),
        ],
        'userscripts': [
          const UserscriptRule(
            id: 'us_custom',
            name: 'My Script',
            matchPattern: '*://*.example.com/*',
            css: 'body { color: red; }',
          ).toJson(),
        ],
        'allowlistedHosts': ['trusted.org'],
        'customFilterRules': ['||ads.bad.com^'],
        'forceDarkSites': {'bright.org': true},
        'zappedSelectors': {
          'news.org': ['.popup'],
        },
        'boosts': {
          'docs.org': const SiteBoost(fontScale: 120).toJson(),
        },
        'settings': const BrowserSettings(themeMode: 'oled').toJson(),
        'activeSpaceId': 'space_personal',
        'activeTabId': 'tab_legacy',
        'totalTrackersBlocked': 42,
      };

      SharedPreferences.setMockInitialValues({
        'aether_zen_state_v2': jsonEncode(legacyPayload),
      });

      final ctrl1 = BrowserController(
        storageDirectory: tempDir,
        observeLifecycle: false,
      );
      await ctrl1.init();
      await ctrl1.flushPersistence();

      // Verify all 4 atomic JSON files were written and legacy key removed
      expect(File('${tempDir.path}/boot.json').existsSync(), isTrue);
      expect(File('${tempDir.path}/history.json').existsSync(), isTrue);
      expect(File('${tempDir.path}/library.json').existsSync(), isTrue);
      expect(File('${tempDir.path}/extensions.json').existsSync(), isTrue);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('aether_zen_state_v2'), isNull);
      ctrl1.dispose();

      // Cold restart from split JSON files: verify fast boot + deferred hydration
      final ctrl2 = BrowserController(
        storageDirectory: tempDir,
        observeLifecycle: false,
      );
      await ctrl2.init();
      expect(ctrl2.initialized, isTrue);
      expect(ctrl2.settings.themeMode, 'oled');
      expect(ctrl2.activeTab.url, 'https://flutter.dev');
      expect(ctrl2.totalTrackersBlocked, 42);

      await ctrl2.ensureHydrated();
      expect(ctrl2.isBookmarked('https://dart.dev'), isTrue);
      expect(ctrl2.history.first.visitCount, 3);
      expect(ctrl2.downloads.first.status, 'failed'); // reconciled stale downloading
      expect(ctrl2.isSiteAllowlisted('https://www.trusted.org/a'), isTrue);
      expect(ctrl2.isForceDarkForUrl('https://bright.org/x'), isTrue);
      expect(ctrl2.boostForHost('docs.org').fontScale, 120);
      expect(ctrl2.userscripts.any((u) => u.id == 'us_custom'), isTrue);

      // Verify per-slice dirty flag isolation: adding a bookmark dirties ONLY library
      ctrl2.toggleBookmarkForActiveTab();
      expect(ctrl2.hasDirtyLibrary, isTrue);
      expect(ctrl2.hasDirtyBoot, isFalse);
      expect(ctrl2.hasDirtyHistory, isFalse);
      expect(ctrl2.hasDirtyExtensions, isFalse);

      await ctrl2.flushPersistence();
      ctrl2.dispose();
    });
  });

  group('O(1) Caches & Omnibox Suggestions', () {
    test('activeSpaceTabCount, tabCountInSpace & getSuggestions deduplication',
        () async {
      final ctrl = BrowserController(observeLifecycle: false);
      await ctrl.init();

      expect(ctrl.activeSpaceTabCount, 1);
      final t1 = await ctrl.openUrlInNewTab('https://docs.flutter.dev/perf');
      expect(ctrl.activeSpaceTabCount, 2);
      expect(ctrl.tabCountInSpace(ctrl.activeSpaceId), 2);
      expect(ctrl.activeSpaceTabCountNotifier.value, 2);

      ctrl.toggleBookmarkForActiveTab();
      expect(ctrl.isBookmarked('https://docs.flutter.dev/perf'), isTrue);

      // Record history for the same URL via native event
      ctrl.handleNativeEventForTest({
        'type': 'locationChange',
        'tabId': t1.id,
        'url': 'https://docs.flutter.dev/perf',
      });

      final suggs = ctrl.getSuggestions('flutter');
      final matchingUrls =
          suggs.where((s) => s.url == 'https://docs.flutter.dev/perf').toList();
      // Deduplicated across open tab / bookmark / history via Set<String>
      expect(matchingUrls.length, 1);

      ctrl.dispose();
    });
  });
}
