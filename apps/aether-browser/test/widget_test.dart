import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aether_browser/main.dart';
import 'package:aether_browser/models/browser_models.dart';
import 'package:aether_browser/screens/extensions_screen.dart';
import 'package:aether_browser/screens/library_screen.dart';
import 'package:aether_browser/screens/omnibox_overlay.dart';
import 'package:aether_browser/screens/settings_screen.dart';
import 'package:aether_browser/screens/tab_studio_sheet.dart';
import 'package:aether_browser/state/browser_controller.dart';
import 'package:aether_browser/theme/aether_theme.dart';
import 'package:aether_browser/widgets/shield_boost_sheet.dart';

void main() {
  final List<MethodCall> recordedEngineCalls = <MethodCall>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    recordedEngineCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.aether.browser/events'),
      (call) async => null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.aether.browser/engine'),
      (call) async {
        recordedEngineCalls.add(call);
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

  group('Core Zen, Shield, Search & YouTube Controller Tests', () {
    test('initializes default Zen workspaces with container isolation & routing',
        () async {
      final ctrl = BrowserController();
      await ctrl.init();

      expect(ctrl.initialized, isTrue);
      expect(ctrl.spaces.length, 4);
      final work = ctrl.spaces.firstWhere((s) => s.id == 'space_work');
      expect(work.useContainerIsolation, isTrue);
      expect(work.containerContextId, 'aether_space_space_work');
      expect(
        ctrl.matchSpaceRoute('https://github.com/zen-browser')?.id,
        'space_work',
      );

      ctrl.dispose();
    });

    test('Google default search, 1-tap engine switch, URL detection & Speed Dial',
        () async {
      final ctrl = BrowserController();
      await ctrl.init();

      expect(ctrl.settings.activeSearchEngine.id, 'google');
      expect(
        ctrl.resolveInputToUrl('flutter optimization'),
        startsWith('https://www.google.com/search?q='),
      );

      await ctrl.selectSearchEngine('brave');
      expect(ctrl.settings.activeSearchEngine.id, 'brave');
      expect(
        ctrl.resolveInputToUrl('zen browser'),
        startsWith('https://search.brave.com/search?q='),
      );

      // URL containing ?q= is recognized as a URL, not a search query
      final urlSugg = ctrl.getSuggestions('https://example.com/find?q=dart');
      expect(urlSugg.any((s) => s.type == 'url'), isTrue);

      // Plain search query is recognized as search
      final querySugg = ctrl.getSuggestions('best flutter tips');
      expect(querySugg.any((s) => s.type == 'search'), isTrue);

      // Navigating to a search then returning home and tapping a Speed Dial URL
      // must load the Speed Dial URL, never the previous search URL.
      await ctrl.navigateCurrentTab('https://www.google.com/search?q=cats');
      expect(ctrl.activeTab.url, 'https://www.google.com/search?q=cats');
      await ctrl.navigateCurrentTab(kHomeUrl);
      expect(ctrl.activeTab.isHomePage, isTrue);
      await ctrl.navigateCurrentTab('https://github.com');
      expect(ctrl.activeTab.url, 'https://github.com');

      ctrl.dispose();
    });

    test('Tab Repositioning: Essentials, Pinned, Folders, Ungrouped & Boundary Crossing',
        () async {
      final ctrl = BrowserController();
      await ctrl.init();

      final t1 = await ctrl.openUrlInNewTab('https://one.example.com');
      final t2 = await ctrl.openUrlInNewTab('https://two.example.com');
      final t3 = await ctrl.openUrlInNewTab('https://three.example.com');
      final t4 = await ctrl.openUrlInNewTab('https://four.example.com');

      // Closing a middle tab and adding a new one never creates duplicate sortOrders
      await ctrl.closeTab(t2.id);
      final t5 = await ctrl.openUrlInNewTab('https://five.example.com');
      final spaceOrders =
          ctrl.tabsInSpace(ctrl.activeSpaceId).map((t) => t.sortOrder).toList();
      expect(spaceOrders.toSet().length, spaceOrders.length);

      // Reorder ungrouped tabs by ID
      ctrl.reorderTabById(t5.id, t1.id);
      final afterIdReorder =
          ctrl.tabsInSpace(ctrl.activeSpaceId).map((t) => t.id).toList();
      expect(afterIdReorder.indexOf(t5.id), lessThan(afterIdReorder.indexOf(t1.id)));

      // Reorder Essentials by ID
      ctrl.toggleEssentialTab(t3.id);
      ctrl.toggleEssentialTab(t4.id);
      expect(ctrl.essentialTabs.map((t) => t.id).toList(), [t3.id, t4.id]);
      ctrl.reorderTabById(t4.id, t3.id);
      expect(ctrl.essentialTabs.map((t) => t.id).toList(), [t4.id, t3.id]);

      // Dragging an unpinned tab onto the pinned section via reorderTabsInSpace
      // aligns isPinned so it stays at index 0 instead of snapping back!
      final pinTab = await ctrl.openUrlInNewTab('https://pinned.example.com');
      ctrl.togglePinTab(pinTab.id);
      final beforeList = ctrl.tabsInSpace(ctrl.activeSpaceId);
      expect(beforeList.first.id, pinTab.id);
      final draggedIdx = beforeList.indexWhere((t) => t.id == t1.id);
      expect(draggedIdx, greaterThan(0));

      ctrl.reorderTabsInSpace(ctrl.activeSpaceId, draggedIdx, 0);
      final afterList = ctrl.tabsInSpace(ctrl.activeSpaceId);
      expect(afterList.first.id, t1.id);
      expect(afterList.first.isPinned, isTrue);

      // Moving a pinned tab into a folder auto-unpins it
      final folder = ctrl.createFolder(name: 'Dev', colorValue: 0xFF34D399);
      ctrl.moveTabToFolder(pinTab.id, folder.id);
      final moved = ctrl.allTabs.firstWhere((t) => t.id == pinTab.id);
      expect(moved.folderId, folder.id);
      expect(moved.isPinned, isFalse);

      ctrl.dispose();
    });

    test('Theme Switching (Dark / OLED / Light / Auto) syncs themeNotifier & GeckoView',
        () async {
      final ctrl = BrowserController();
      await ctrl.init();

      var themeRebuilds = 0;
      ctrl.themeNotifier.addListener(() => themeRebuilds++);

      // Unrelated setting does not rebuild root MaterialApp theme
      await ctrl.updateSettings(ctrl.settings.copyWith(compactMode: true));
      expect(themeRebuilds, 0);

      recordedEngineCalls.clear();
      await ctrl.updateSettings(ctrl.settings.copyWith(themeMode: 'oled'));
      expect(themeRebuilds, 1);
      expect(
        recordedEngineCalls.any((c) =>
            c.method == 'setViewportBackgroundColor' &&
            (c.arguments as Map)['color'] == 0xFF000000),
        isTrue,
      );
      final oledGrad = AetherTheme.workspaceGradient(
        ctrl.activeSpace,
        Brightness.dark,
        oled: true,
      );
      expect(oledGrad.colors[1], Colors.black);
      expect(oledGrad.colors[2], Colors.black);

      recordedEngineCalls.clear();
      await ctrl.updateSettings(ctrl.settings.copyWith(themeMode: 'light'));
      expect(themeRebuilds, 2);
      expect(
        recordedEngineCalls.any((c) =>
            c.method == 'updatePrivacySettings' &&
            (c.arguments as Map)['colorScheme'] == 'light'),
        isTrue,
      );
      expect(
        recordedEngineCalls.any((c) =>
            c.method == 'setViewportBackgroundColor' &&
            (c.arguments as Map)['color'] == 0xFFF4F6FB),
        isTrue,
      );

      recordedEngineCalls.clear();
      await ctrl.updateSettings(ctrl.settings.copyWith(themeMode: 'system'));
      expect(themeRebuilds, 3);
      expect(
        recordedEngineCalls.any((c) =>
            c.method == 'updatePrivacySettings' &&
            (c.arguments as Map)['colorScheme'] == 'system'),
        isTrue,
      );

      ctrl.dispose();
    });

    test('Desktop mode sends desktopMode key; YouTube Pro Mode & Shield work cleanly',
        () async {
      final ctrl = BrowserController();
      await ctrl.init();

      await ctrl.navigateCurrentTab('https://m.youtube.com/watch?v=dQw4w9WgXcQ');
      expect(ctrl.activeTab.isYouTube, isTrue);

      recordedEngineCalls.clear();
      await ctrl.toggleDesktopMode();
      expect(
        recordedEngineCalls.any((c) =>
            c.method == 'setDesktopMode' &&
            (c.arguments as Map)['desktopMode'] == true),
        isTrue,
      );

      await ctrl.cycleYoutubeSpeed();
      expect(ctrl.youtubeSpeed, 1.25);
      await ctrl.toggleYoutubeLoop();
      expect(ctrl.youtubeLoop, isTrue);

      // Chrome-style Empty Cache & Hard Reload + Clear Cache Only
      recordedEngineCalls.clear();
      await ctrl.emptyCacheAndReload();
      expect(
        recordedEngineCalls.any((c) =>
            c.method == 'clearBrowsingData' &&
            (c.arguments as Map)['cache'] == true &&
            (c.arguments as Map)['cookies'] == false),
        isTrue,
      );
      expect(
        recordedEngineCalls.any((c) =>
            c.method == 'reload' &&
            (c.arguments as Map)['bypassCache'] == true),
        isTrue,
      );

      recordedEngineCalls.clear();
      await ctrl.clearCacheOnly();
      expect(
        recordedEngineCalls.any((c) =>
            c.method == 'clearBrowsingData' &&
            (c.arguments as Map)['cache'] == true &&
            (c.arguments as Map)['siteData'] == false),
        isTrue,
      );

      // Tracking parameter stripper
      expect(
        ctrl.cleanUrl(
          'https://example.com/post?id=42&utm_source=twitter&fbclid=xyz123',
        ),
        'https://example.com/post?id=42',
      );

      // Shield toggle on site
      await ctrl.toggleAdBlockerForSite('https://www.example.com/news');
      expect(ctrl.isSiteAllowlisted('https://example.com/page'), isTrue);
      await ctrl.toggleAdBlockerForSite('https://example.com/news');
      expect(ctrl.isSiteAllowlisted('https://example.com/page'), isFalse);

      // Split View + RAM Unloader + Glance
      final t1 = await ctrl.openUrlInNewTab('https://news.ycombinator.com');
      final t2 = await ctrl.openUrlInNewTab('https://en.wikipedia.org');
      await ctrl.openSplitViewWithTab(t1.id);
      expect(ctrl.isSplitViewActive, isTrue);
      final unloaded = await ctrl.sleepInactiveTabs();
      expect(unloaded, greaterThanOrEqualTo(1));
      expect(ctrl.allTabs.firstWhere((t) => t.id == t1.id).isSleeping, isFalse);
      expect(ctrl.allTabs.firstWhere((t) => t.id == t2.id).isSleeping, isFalse);
      await ctrl.closeSplitView();

      await ctrl.openGlance('https://mozilla.org', title: 'Mozilla');
      expect(ctrl.isGlanceOpen, isTrue);
      await ctrl.promoteGlanceToFullTab();
      expect(ctrl.isGlanceOpen, isFalse);
      expect(ctrl.activeTab.url, 'https://mozilla.org');

      ctrl.dispose();
    });
  });

  group('Production Smoke Tests (360x780 Narrow Phone Viewport)', () {
    void configurePhoneViewport(WidgetTester tester) {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets(
      'App shell, Frosted Glass Bottom Bar, YouTube Pro Bar, Pure PiP & Locked Space',
      (WidgetTester tester) async {
        configurePhoneViewport(tester);

        final ctrl = BrowserController();
        await tester.runAsync(() => ctrl.init());

        await tester.pumpWidget(AetherBrowserApp(controller: ctrl));
        await tester.pumpAndSettle();

        // Start Page renders cleanly on 360px phone
        expect(find.text('Aether'), findsOneWidget);
        expect(find.text('SPEED DIAL'), findsOneWidget);
        expect(find.text('Google'), findsWidgets);

        // Switch through all theme modes live and confirm zero overflow
        for (final mode in ['oled', 'light', 'system', 'dark']) {
          await tester.runAsync(
            () => ctrl.updateSettings(ctrl.settings.copyWith(themeMode: mode)),
          );
          await tester.pumpAndSettle();
        }

        // Open Zen Vertical Sidebar via tab count squircle ("1")
        await tester.tap(find.text('1'));
        await tester.pumpAndSettle();
        expect(find.text('Sweep'), findsOneWidget);
        expect(find.text('Folder'), findsOneWidget);

        // Close sidebar
        Navigator.of(tester.element(find.text('Sweep'))).pop();
        await tester.pumpAndSettle();

        // Navigate to a regular website -> Glass Standard Capsule Bar renders host
        await tester.runAsync(
          () => ctrl.navigateCurrentTab('https://docs.flutter.dev/perf'),
        );
        await tester.pumpAndSettle();
        expect(find.text('docs.flutter.dev'), findsWidgets);
        expect(find.text('PiP'), findsNothing);

        // Navigate to YouTube -> Smoked Glass YouTube Pro Bar appears
        await tester.runAsync(
          () => ctrl.navigateCurrentTab('https://m.youtube.com/watch?v=abc123'),
        );
        await tester.pumpAndSettle();
        expect(find.text('PiP'), findsOneWidget);
        expect(find.text('1x'), findsOneWidget);

        // Tap 1x speed pill -> cycles to 1.25x
        await tester.tap(find.text('1x'));
        await tester.pumpAndSettle();
        expect(find.text('1.25x'), findsOneWidget);

        // Create a locked space and lock it -> Locked Screen shown, PIN never leaked
        ctrl.createSpace(
          name: 'Secret Vault',
          iconKey: 'shield',
          colorValue: 0xFFC084FC,
          isLocked: true,
        );
        ctrl.lockSpacesNow();
        await tester.pumpAndSettle();
        expect(find.text('Secret Vault is Locked'), findsOneWidget);
        expect(find.textContaining('1234'), findsNothing);

        // Unlock with PIN
        expect(ctrl.unlockSpacesWithPin('1234'), isTrue);
        await tester.pumpAndSettle();
        expect(find.text('Secret Vault is Locked'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        ctrl.dispose();
      },
    );

    testWidgets(
      'SettingsScreen interactive Theme Switcher (Dark / OLED / Light / Auto) & YouTube Pro',
      (WidgetTester tester) async {
        configurePhoneViewport(tester);

        final ctrl = BrowserController();
        await tester.runAsync(() => ctrl.init());

        await tester.pumpWidget(
          ValueListenableBuilder(
            valueListenable: ctrl.themeNotifier,
            builder: (context, _, _) {
              final accent = Color(ctrl.settings.accentColorValue);
              return MaterialApp(
                themeMode: AetherTheme.resolveThemeMode(ctrl.settings),
                theme: AetherTheme.buildTheme(
                  brightness: Brightness.light,
                  accent: accent,
                ),
                darkTheme: AetherTheme.buildTheme(
                  brightness: Brightness.dark,
                  accent: accent,
                  oled: ctrl.settings.themeMode == 'oled',
                ),
                home: SettingsScreen(controller: ctrl),
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        // Scroll to YouTube Native Pro Mode section and verify
        await tester.scrollUntilVisible(
          find.text('YouTube Native App Experience'),
          200,
        );
        expect(find.text('YouTube Native App Experience'), findsOneWidget);

        // Scroll to Appearance / Theme Switcher and test all 4 modes
        await tester.scrollUntilVisible(
          find.text('OLED'),
          200,
        );
        await tester.ensureVisible(find.text('OLED'));
        await tester.pumpAndSettle();

        // Tap OLED
        await tester.tap(find.text('OLED'));
        await tester.pumpAndSettle();
        expect(ctrl.settings.themeMode, 'oled');
        expect(
          Theme.of(tester.element(find.text('OLED'))).scaffoldBackgroundColor,
          const Color(0xFF000000),
        );

        // Tap Light
        await tester.tap(find.text('Light'));
        await tester.pumpAndSettle();
        expect(ctrl.settings.themeMode, 'light');
        expect(
          Theme.of(tester.element(find.text('Light'))).brightness,
          Brightness.light,
        );

        // Tap Auto
        await tester.tap(find.text('Auto'));
        await tester.pumpAndSettle();
        expect(ctrl.settings.themeMode, 'system');

        // Tap Dark inside Theme Mode SegmentedButton
        await tester.tap(
          find.descendant(
            of: find.byType(SegmentedButton<String>),
            matching: find.text('Dark'),
          ),
        );
        await tester.pumpAndSettle();
        expect(ctrl.settings.themeMode, 'dark');

        await tester.pumpWidget(const SizedBox.shrink());
        ctrl.dispose();
      },
    );

    testWidgets(
      'TabStudioScreen (Grid / Tree / Compact List), Omnibox, ShieldBoost, Extensions & Library smoke tests',
      (WidgetTester tester) async {
        configurePhoneViewport(tester);

        final ctrl = BrowserController();
        await tester.runAsync(() => ctrl.init());
        await tester.runAsync(() async {
          final f = ctrl.createFolder(name: 'Reading', colorValue: 0xFF34D399);
          final t1 = await ctrl.openUrlInNewTab('https://news.ycombinator.com');
          final t2 = await ctrl.openUrlInNewTab('https://flutter.dev');
          await ctrl.openUrlInNewTab('https://github.com/zen-browser');
          ctrl.toggleBookmarkForActiveTab();
          ctrl.moveTabToFolder(t2.id, f.id);
          ctrl.togglePinTab(t1.id);
        });

        final darkTheme = AetherTheme.buildTheme(
          brightness: Brightness.dark,
          accent: const Color(0xFF8C9EFF),
        );

        // 1. TabStudioScreen across all 3 view modes (Grid, Tree, Compact List)
        await tester.pumpWidget(
          MaterialApp(
            theme: darkTheme,
            home: TabStudioScreen(controller: ctrl),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Personal ·'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.account_tree_rounded));
        await tester.pumpAndSettle();
        expect(ctrl.settings.tabViewMode, 'tree');
        expect(find.text('Reading'), findsWidgets);

        await tester.tap(find.byIcon(Icons.view_list_rounded));
        await tester.pumpAndSettle();
        expect(ctrl.settings.tabViewMode, 'list');
        expect(find.byType(ReorderableDragStartListener), findsWidgets);

        // 2. OmniboxOverlay with slash command input
        await tester.pumpWidget(
          MaterialApp(
            theme: darkTheme,
            home: Scaffold(
              body: OmniboxOverlay(
                controller: ctrl,
                onClose: () {},
                onCommand: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '/comp');
        await tester.pumpAndSettle();
        expect(find.text('/compact'), findsOneWidget);

        // 3. ShieldBoostSheet (both Shield & Boosts tabs)
        await tester.pumpWidget(
          MaterialApp(
            theme: darkTheme,
            home: Scaffold(
              body: ShieldBoostSheet(controller: ctrl),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Aether Shield'), findsOneWidget);
        await tester.tap(find.text('Zen Boosts'));
        await tester.pumpAndSettle();
        expect(find.text('Reset Boost'), findsOneWidget);

        // 4. ExtensionsScreen (Installed, Add-ons Store, Userscripts)
        await tester.pumpWidget(
          MaterialApp(
            theme: darkTheme,
            home: ExtensionsScreen(
              controller: ctrl,
              onOpenUrlInBrowser: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Store'));
        await tester.pumpAndSettle();
        expect(find.text('Real Firefox WebExtensions'), findsOneWidget);
        await tester.tap(find.textContaining('Scripts ('));
        await tester.pumpAndSettle();
        expect(find.text('New Script / CSS'), findsOneWidget);

        // 5. LibraryScreen (Bookmarks, History, Closed, Downloads)
        await tester.pumpWidget(
          MaterialApp(
            theme: darkTheme,
            home: LibraryScreen(
              controller: ctrl,
              onOpenUrl: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Library'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        ctrl.dispose();
      },
    );
  });
}
