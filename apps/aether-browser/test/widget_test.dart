import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aether_browser/main.dart';
import 'package:aether_browser/models/browser_models.dart';
import 'package:aether_browser/state/browser_controller.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Zen & Aether Shield BrowserController tests', () {
    test('initializes default Zen workspaces with container isolation & routing',
        () async {
      final ctrl = BrowserController();
      await ctrl.init();

      expect(ctrl.initialized, isTrue);
      expect(ctrl.spaces.length, 4);
      final work = ctrl.spaces.firstWhere((s) => s.id == 'space_work');
      expect(work.useContainerIsolation, isTrue);
      expect(work.containerContextId, 'aether_space_space_work');
      expect(ctrl.matchSpaceRoute('https://github.com/zen-browser')?.id,
          'space_work');

      ctrl.dispose();
    });

    test('supports Zen Essentials, Pinned URL reset, Custom Rename & Sweep',
        () async {
      final ctrl = BrowserController();
      await ctrl.init();

      final ess = await ctrl.openUrlInNewTab('https://calendar.google.com');
      ctrl.toggleEssentialTab(ess.id);
      expect(ctrl.essentialTabs.length, 1);

      final pinned = await ctrl.openUrlInNewTab('https://github.com');
      ctrl.togglePinTab(pinned.id);
      ctrl.renameTab(pinned.id, 'My Code');
      expect(
        ctrl.allTabs.firstWhere((t) => t.id == pinned.id).displayTitle,
        'My Code',
      );

      final temp1 = await ctrl.openUrlInNewTab('https://example.com/1');
      final active = await ctrl.openUrlInNewTab('https://example.com/2');
      expect(ctrl.activeTabId, active.id);

      final swept = await ctrl.sweepUnpinnedTabs();
      expect(swept, greaterThanOrEqualTo(1));
      expect(ctrl.allTabs.any((t) => t.id == temp1.id), isFalse);
      expect(ctrl.allTabs.any((t) => t.id == pinned.id), isTrue);
      expect(ctrl.essentialTabs.any((t) => t.id == ess.id), isTrue);

      ctrl.dispose();
    });

    test('supports Locked Spaces PIN unlock/relock & Nested Tab Folders',
        () async {
      final ctrl = BrowserController();
      await ctrl.init();

      ctrl.createSpace(
        name: 'Vault',
        iconKey: 'shield',
        colorValue: 0xFFC084FC,
        isLocked: true,
      );
      final vault = ctrl.activeSpace;
      expect(ctrl.isSpaceCurrentlyLocked(vault), isFalse); // unlocked on create
      ctrl.lockSpacesNow();
      expect(ctrl.isSpaceCurrentlyLocked(vault), isTrue);
      expect(ctrl.unlockSpacesWithPin('0000'), isFalse);
      expect(ctrl.unlockSpacesWithPin('1234'), isTrue);
      expect(ctrl.isSpaceCurrentlyLocked(vault), isFalse);

      final root = ctrl.createFolder(name: 'Docs', colorValue: 0xFF34D399);
      final sub = ctrl.createFolder(
        name: 'API',
        colorValue: 0xFF8C9EFF,
        parentFolderId: root.id,
      );
      final tab = await ctrl.openUrlInNewTab('https://docs.flutter.dev');
      ctrl.moveTabToFolder(tab.id, sub.id);
      expect(ctrl.allTabs.firstWhere((t) => t.id == tab.id).folderId, sub.id);

      ctrl.dispose();
    });

    test('supports Zen Split View, Glance preview promote, and RAM Unloader',
        () async {
      final ctrl = BrowserController();
      await ctrl.init();

      final t1 = await ctrl.openUrlInNewTab('https://news.ycombinator.com');
      final t2 = await ctrl.openUrlInNewTab('https://en.wikipedia.org');
      final t3 = await ctrl.openUrlInNewTab('https://duckduckgo.com');

      await ctrl.openSplitViewWithTab(t2.id);
      expect(ctrl.isSplitViewActive, isTrue);
      expect(ctrl.splitTabId, t2.id);

      // RAM unloader never unloads active tab OR split view tab!
      final unloaded = await ctrl.sleepInactiveTabs();
      expect(unloaded, 1);
      expect(ctrl.allTabs.firstWhere((t) => t.id == t1.id).isSleeping, isTrue);
      expect(ctrl.allTabs.firstWhere((t) => t.id == t2.id).isSleeping, isFalse);
      expect(ctrl.allTabs.firstWhere((t) => t.id == t3.id).isSleeping, isFalse);

      await ctrl.closeSplitView();
      expect(ctrl.isSplitViewActive, isFalse);

      // Zen Glance open + promote to real tab
      await ctrl.openGlance('https://mozilla.org', title: 'Mozilla');
      expect(ctrl.isGlanceOpen, isTrue);
      await ctrl.promoteGlanceToFullTab();
      expect(ctrl.isGlanceOpen, isFalse);
      expect(ctrl.activeTab.url, 'https://mozilla.org');

      ctrl.dispose();
    });

    test('Aether Shield allowlist, custom filters, Clean URL & Slash commands',
        () async {
      final ctrl = BrowserController();
      await ctrl.init();

      // Tracking parameter stripper
      expect(
        ctrl.cleanUrl(
          'https://example.com/post?id=42&utm_source=twitter&fbclid=xyz123',
        ),
        'https://example.com/post?id=42',
      );

      // uBlock-class per-site toggle & custom rules
      await ctrl.toggleAdBlockerForSite('https://www.example.com/news');
      expect(ctrl.isSiteAllowlisted('https://example.com/page'), isTrue);
      await ctrl.toggleAdBlockerForSite('https://example.com/news');
      expect(ctrl.isSiteAllowlisted('https://example.com/page'), isFalse);

      await ctrl.addCustomFilterRule('||ads.badsite.com^');
      expect(ctrl.customFilterRules, contains('||ads.badsite.com^'));

      // Zen Boosts
      await ctrl.saveBoostForHost(
        'example.com',
        const SiteBoost(enabled: true, fontScale: 115, brightness: 90),
      );
      expect(ctrl.boostForHost('example.com').fontScale, 115);

      // Slash commands in Floating URL Bar
      final cmds = ctrl.getSuggestions('/comp');
      expect(cmds.any((s) => s.commandId == 'compact'), isTrue);

      ctrl.dispose();
    });
  });

  testWidgets('AetherBrowserApp renders Zen Start Page, Capsule Bar & Sidebar',
      (WidgetTester tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.aether.browser/events'),
      (call) async => null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.aether.browser/engine'),
      (call) async => null,
    );

    final ctrl = BrowserController();
    await tester.runAsync(() => ctrl.init());

    await tester.pumpWidget(AetherBrowserApp(controller: ctrl));
    await tester.pumpAndSettle();

    expect(find.text('Aether'), findsOneWidget);
    expect(find.text('SPEED DIAL'), findsOneWidget);
    expect(find.text('Search or /command'), findsOneWidget);

    // Tap tab count pill ("1") to slide open the Zen Vertical Sidebar
    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();
    expect(find.text('Sweep'), findsOneWidget);
    expect(find.text('Folder'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    ctrl.dispose();
  });
}
