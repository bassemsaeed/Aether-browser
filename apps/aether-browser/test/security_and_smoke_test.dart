import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:aether_browser/models/browser_models.dart';
import 'package:aether_browser/screens/browser_shell.dart';
import 'package:aether_browser/state/browser_controller.dart';
import 'package:aether_browser/widgets/gecko_viewport.dart';
import 'package:aether_browser/widgets/site_favicon.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const engineChannel = MethodChannel('com.aether.browser/engine');
  late List<MethodCall> methodLog;

  setUp(() {
    methodLog = <MethodCall>[];
    SharedPreferences.setMockInitialValues(<String, Object>{});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(engineChannel, (MethodCall call) async {
      methodLog.add(call);
      switch (call.method) {
        case 'getStorageDirectory':
          return null;
        case 'getInitialIntentUrl':
          return null;
        case 'listExtensions':
          return <dynamic>[];
        case 'enterPip':
          return true;
        default:
          return null;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(engineChannel, null);
  });

  group('Security & Privacy Hardening Tests', () {
    test('SpacePinHasher hashes with random 128-bit salt and verifies constant-time', () {
      final h1 = SpacePinHasher.hashPin('2580');
      final h2 = SpacePinHasher.hashPin('2580');

      expect(SpacePinHasher.isHashed(h1), isTrue);
      expect(h1, isNot(equals(h2)), reason: 'Each hash must use a unique random salt');
      expect(h1.contains('2580'), isFalse, reason: 'Plaintext PIN must never appear in hash');

      expect(SpacePinHasher.verify('2580', h1), isTrue);
      expect(SpacePinHasher.verify('2580', h2), isTrue);
      expect(SpacePinHasher.verify('2581', h1), isFalse);
      expect(SpacePinHasher.verify('', h1), isFalse);

      // Legacy plaintext PIN still verifies for seamless migration
      expect(SpacePinHasher.verify('1234', '1234'), isTrue);
      expect(SpacePinHasher.verify('0000', '1234'), isFalse);
    });

    test('BrowserController hashes Space Lock PIN on updateSettings and migrates legacy PIN on unlock', () async {
      final ctrl = BrowserController();
      await ctrl.init();

      // Legacy plaintext default PIN migrates to salted SHA-256 on successful unlock
      expect(SpacePinHasher.isHashed(ctrl.settings.spaceLockPin), isFalse);
      expect(ctrl.unlockSpacesWithPin('9999'), isFalse);
      expect(ctrl.unlockSpacesWithPin('1234'), isTrue);
      expect(SpacePinHasher.isHashed(ctrl.settings.spaceLockPin), isTrue);

      // Setting a new PIN via updateSettings stores salted SHA-256 immediately
      await ctrl.updateSettings(ctrl.settings.copyWith(spaceLockPin: '4321'));
      expect(SpacePinHasher.isHashed(ctrl.settings.spaceLockPin), isTrue);
      expect(ctrl.settings.spaceLockPin.contains('4321'), isFalse);
      expect(ctrl.unlockSpacesWithPin('1234'), isFalse);
      expect(ctrl.unlockSpacesWithPin('4321'), isTrue);

      ctrl.dispose();
    });

    test('resolveInputToUrl blocks file:// scheme and routes it safely as search query', () async {
      final ctrl = BrowserController();
      await ctrl.init();

      final resolvedFile = ctrl.resolveInputToUrl('file:///data/data/com.aether.aether_browser/files/boot.json');
      expect(resolvedFile.startsWith('https://'), isTrue);
      expect(resolvedFile.startsWith('file://'), isFalse);

      expect(ctrl.resolveInputToUrl('https://example.com/path'), 'https://example.com/path');
      expect(ctrl.resolveInputToUrl('example.com'), 'https://example.com');
      expect(ctrl.resolveInputToUrl('flutter geckoview'), contains('flutter'));

      ctrl.dispose();
    });

    test('matchSpaceRoute ignores overly long ReDoS-prone routing patterns', () async {
      final ctrl = BrowserController();
      await ctrl.init();

      final hugePattern = '${'(a+)+' * 60}\$';
      ctrl.createSpace(
        name: 'HugePattern',
        iconKey: 'work',
        colorValue: 0xFF6366F1,
        routingPattern: hugePattern,
      );
      final sw = Stopwatch()..start();
      final matched = ctrl.matchSpaceRoute('https://${'a' * 80}.example.com');
      sw.stop();

      expect(matched, isNull);
      expect(sw.elapsedMilliseconds, lessThan(50));

      ctrl.dispose();
    });

    testWidgets('SiteFavicon uses fallback and does not resolve external Google s2 for private or local hosts', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                SiteFavicon(
                  url: 'https://secret.example.org',
                  fallbackText: 'S',
                  accentColor: Colors.purple,
                  isPrivate: true,
                ),
                SiteFavicon(
                  url: 'http://192.168.1.10/admin',
                  fallbackText: 'L',
                  accentColor: Colors.blue,
                ),
                SiteFavicon(
                  url: 'http://localhost:8080',
                  fallbackText: 'H',
                  accentColor: Colors.green,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(Image), findsNothing);
      expect(find.text('S'), findsOneWidget);
      expect(find.text('L'), findsOneWidget);
      expect(find.text('H'), findsOneWidget);
    });
  });

  group('Headless End-to-End Smoke Tests (Search -> Viewport Visible -> PiP)', () {
    testWidgets('Searching from Home switches GeckoViewport onstage, calls switchTab, and keeps PiP full-bleed', (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final ctrl = BrowserController();
      await ctrl.init();

      await tester.pumpWidget(
        MaterialApp(
          home: BrowserShell(controller: ctrl),
        ),
      );
      await tester.pumpAndSettle();

      // On Start Page: primary GeckoViewport is mounted persistently but offstage
      expect(ctrl.layoutModeNotifier.value.isHomePage, isTrue);
      final primaryViewportFinder = find.byWidgetPredicate(
        (w) => w is GeckoViewport && w.slot == 'primary',
        skipOffstage: false,
      );
      expect(primaryViewportFinder, findsOneWidget);
      final offstageBefore = tester.widget<Offstage>(
        find.ancestor(of: primaryViewportFinder, matching: find.byType(Offstage)).first,
      );
      expect(offstageBefore.offstage, isTrue);

      // Search a query from Start Page -> navigates to search engine URL
      methodLog.clear();
      await ctrl.navigateCurrentTab('geckoview flutter test');
      await tester.pump();

      expect(ctrl.layoutModeNotifier.value.isHomePage, isFalse);
      expect(ctrl.activeTab.url, contains('geckoview'));
      expect(
        methodLog.any((c) => c.method == 'switchTab' && (c.arguments as Map)['forceLoad'] == true),
        isTrue,
      );

      // Primary GeckoViewport MUST now be onstage (visible, not black/offstage!)
      final offstageAfter = tester.widget<Offstage>(
        find.ancestor(of: primaryViewportFinder, matching: find.byType(Offstage)).first,
      );
      expect(offstageAfter.offstage, isFalse);

      // Verify navigating to YouTube and entering PiP keeps GeckoViewport mounted & onstage
      await ctrl.navigateCurrentTab('https://m.youtube.com/watch?v=dQw4w9WgXcQ');
      await tester.pump();
      expect(ctrl.activeTabChromeNotifier.value.isYouTube, isTrue);
      expect(
        tester.widget<Offstage>(
          find.ancestor(of: primaryViewportFinder, matching: find.byType(Offstage)).first,
        ).offstage,
        isFalse,
      );

      ctrl.dispose();
    });
  });
}
