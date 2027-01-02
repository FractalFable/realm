import 'dart:async';

import 'package:corsair/src/app_window.dart';
import 'package:corsair/src/corsair_app.dart';
import 'package:corsair/src/updates/app_updates.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

/// A page of a server that has the app for Windows.
class _Page extends AppUpdates {
  int saved = 0;

  @override
  void Function()? get saveWindowsApp =>
      () => saved++;

  @override
  Future<bool> fetch() async => false;

  @override
  Future<void> restart() async {}
}

Finder _key(String name) => find.byKey(ValueKey('corsair_$name'));

void main() {
  setUpAll(loadRealmFonts);

  late MemoryAppStorage storage;
  late List<(String, Object?)> calls;

  void answer(Future<Object?> Function(MethodCall call)? handler) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(AppWindow.channel, handler);

  setUp(() {
    storage = MemoryAppStorage();
    calls = [];
    answer((call) async {
      calls.add((call.method, call.arguments));
      return null;
    });
  });
  tearDown(() => answer(null));

  AppWindow newWindow() {
    final window = AppWindow(storage);
    addTearDown(window.dispose);
    return window;
  }

  Future<void> open(
    WidgetTester tester, {
    AppWindow? window,
    AppUpdates? updates,
    Size size = const Size(1920, 1080),
    double textScale = 1,
    Brightness brightness = .light,
    int color = 0xFF1565C0,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      AppWindowScope(
        window: window,
        child: AppUpdatesScope(
          updates: updates,
          child: CorsairApp(
            brightness: brightness,
            dependencies: CorsairDependencies.offline(
              catalogRepository: const FakeCatalogRepository(),
              storage: storage,
              branding: AppBranding(name: 'Example', primaryColorArgb: color),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  bool isOn(WidgetTester tester) =>
      tester.widget<RealmSwitchTile>(_key('settings_fullscreen')).value;

  test('only the apps for Windows and macOS have a window of their own', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final (platform, keys) in [
      (TargetPlatform.windows, 'F11'),
      (TargetPlatform.macOS, 'Control + Command + F'),
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      final window = AppWindow.open(storage);
      expect(window, isNotNull);
      window?.dispose();
      expect(AppWindow.fullscreenKeys, keys);
    }
    debugDefaultTargetPlatformOverride = .linux;
    expect(AppWindow.open(storage), isNull);
  });

  testWidgets('fullscreen is remembered', (tester) async {
    final window = newWindow();
    await window.restore();
    expect(calls, isEmpty);
    await window.setFullscreen(true);
    await window.setFullscreen(true);
    expect(calls, [('setFullscreen', true)]);

    final next = newWindow();
    await next.restore();
    expect(next.isFullscreen, isTrue);
    await next.setFullscreen(false);
    expect(calls.last, ('setFullscreen', false));

    final last = newWindow();
    await last.restore();
    expect(last.isFullscreen, isFalse);
  });

  testWidgets('follows the player who uses the window itself', (tester) async {
    Future<void> tell(bool value, [String how = 'fullscreenChanged']) =>
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          AppWindow.channel.name,
          AppWindow.channel.codec.encodeMethodCall(MethodCall(how, value)),
          (_) {},
        );
    final window = newWindow();
    await window.restore();
    await tell(true);
    expect(window.isFullscreen, isTrue);
    expect(storage.read('window.fullscreen'), isNotNull);
    await tell(false);
    expect(window.isFullscreen, isFalse);
    expect(storage.read('window.fullscreen'), isNull);

    // macOS could not do it, and the next start tries again.
    await window.setFullscreen(true);
    await tell(false, 'fullscreenFailed');
    expect(window.isFullscreen, isFalse);
    expect(storage.read('window.fullscreen'), isNotNull);
    await window.setFullscreen(true);
    await window.setFullscreen(false);
    calls.clear();

    // This is only the answer to what the app did for a match.
    await window.fill(isFilled: true);
    await tell(true);
    expect(storage.read('window.fullscreen'), isNull);
    expect(calls, [('setFullscreen', true)]);
  });

  testWidgets('fullscreen for a match is not remembered', (tester) async {
    final window = newWindow();
    await window.fill(isFilled: true);
    expect(window.isFilled, isTrue);
    expect(calls, [('setFullscreen', true)]);
    expect(storage.read('window.fullscreen'), isNull);
    await window.fill(isFilled: false);
    expect(window.isFilled, isFalse);
    expect(calls.last, ('setFullscreen', false));
  });

  testWidgets('a window that cannot change says so', (tester) async {
    answer((_) async => throw PlatformException(code: 'not_changed'));
    final window = newWindow();
    await window.setFullscreen(true);
    expect(window.isFullscreen, isFalse);
    expect(storage.read('window.fullscreen'), isNull);
    answer((_) async => throw MissingPluginException());
    await window.setFullscreen(true);
    expect(window.isFullscreen, isFalse);
  });

  testWidgets('the last of two quick changes counts', (tester) async {
    final answers = <Completer<void>>[];
    answer((_) => (answers..add(Completer())).last.future);
    final window = newWindow();
    final on = window.setFullscreen(true);
    final off = window.setFullscreen(false);
    await tester.pump();
    answers[1].complete();
    answers[0].complete();
    await (on, off).wait;
    expect(window.isFullscreen, isFalse);
    expect(storage.read('window.fullscreen'), isNull);
  });

  testWidgets('F11 works on every page, and the switch follows', (
    tester,
  ) async {
    await open(tester, window: newWindow());
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pump();
    expect(calls, [('setFullscreen', true)]);

    await tap(tester, 'settings_button');
    expect(isOn(tester), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pumpAndSettle();
    expect(isOn(tester), isFalse);
    await tap(tester, 'settings_fullscreen');
    expect(isOn(tester), isTrue);
    expect(calls.last, ('setFullscreen', true));

    // Without a frame, the window has no button for it.
    await tap(tester, 'settings_quit');
    expect(calls.last, ('close', null));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_key('settings_page'), findsNothing);

    await tap(tester, 'quick_solo_button');
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pumpAndSettle();
    expect(calls.last, ('setFullscreen', false));
  });

  testWidgets('a browser keeps its own fullscreen', (tester) async {
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tap(tester, 'settings_button');
    expect(_key('settings_fullscreen'), findsNothing);
    expect(_key('settings_quit'), findsNothing);
    expect(calls, isEmpty);
  });

  testWidgets('a page offers the app for Windows if its server has it', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'settings_button');
    expect(_key('settings_windows_app'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    final page = _Page();
    addTearDown(page.dispose);
    await open(tester, updates: page);
    await tap(tester, 'settings_button');
    await tap(tester, 'settings_windows_app');
    expect(page.saved, 1);
  });

  testWidgets('each choice has its own switch for one tap', (tester) async {
    await open(tester);
    await tap(tester, 'settings_button');
    bool confirms(TapChoice choice) =>
        tester.widget<RealmSwitchTile>(_key('confirm_${choice.name}')).value;
    for (final choice in TapChoice.values) {
      expect(confirms(choice), !TapChoice.oneTapAtFirst.contains(choice));
    }
    await tap(tester, 'confirm_counter');
    await tap(tester, 'confirm_target');
    expect(confirms(.counter), isFalse);
    expect(confirms(.target), isTrue);
    expect(confirms(.play), isTrue);
    final kept = PlayerLooks(storage);
    addTearDown(kept.dispose);
    expect(kept.look.oneTap, {
      TapChoice.counter,
      TapChoice.attack,
      TapChoice.block,
      TapChoice.makeRoom,
    });
  });

  testWidgets('the layout of the table is chosen here and kept', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'settings_button');
    TableLayout kept() {
      final looks = PlayerLooks(storage);
      addTearDown(looks.dispose);
      return looks.look.layout;
    }

    expect(kept(), TableLayout.wide);
    await tap(tester, 'table_layout_playmats');
    expect(kept(), TableLayout.playmats);
    await tap(tester, 'table_layout_wide');
    expect(kept(), TableLayout.wide);
  });

  for (final isInMatch in [false, true]) {
    final place = isInMatch ? 'during a match' : 'at home';
    testWidgets('the open settings show new colors at once, $place', (
      tester,
    ) async {
      await open(tester);
      if (isInMatch) {
        await tap(tester, 'quick_solo_button');
        await tap(tester, 'table_menu');
        await tap(tester, 'table_settings');
      } else {
        await tap(tester, 'settings_button');
      }
      RealmStyle styleOf(String name) =>
          RealmStyle.of(tester.element(_key(name)));
      expect(styleOf('settings_page').brightness, Brightness.light);

      await tap(tester, 'look_dark');
      expect(styleOf('settings_page').brightness, Brightness.dark);
      await tap(tester, 'look_light');
      await tap(tester, 'look_app_color_teal');
      expect(styleOf('settings_page').brightness, Brightness.light);
      expect(
        styleOf('settings_page').brand.toARGB32(),
        LookColor.teal.vivid.toARGB32(),
      );

      // The page behind it has the same, and so has what opens from here.
      final page = styleOf('settings_page');
      await tap(tester, 'settings_looks');
      expect(styleOf('look_mine'), page);
      if (!isInMatch) return;
      Navigator.of(tester.element(_key('look_mine')))
        ..pop()
        ..pop();
      await tester.pumpAndSettle();
      expect(RealmStyle.of(tester.element(find.byType(GameTableScreen))), page);
    });
  }

  testWidgets('the settings also open during a match', (tester) async {
    await open(tester);
    await tap(tester, 'quick_solo_button');
    await tap(tester, 'table_menu');
    await tap(tester, 'table_settings');
    expect(_key('sound_switch'), findsOneWidget);
    // A backup would change what the match goes on with.
    expect(_key('settings_backup'), findsNothing);
    await tap(tester, 'settings_looks');
    await tap(tester, 'looks_back');
    await tap(tester, 'settings_back');
    expect(_key('table_menu'), findsOneWidget);
  });

  for (final (size, textScale, brightness, color) in const [
    (Size(1920, 1080), 1.0, Brightness.dark, 0xFF6B2D5C),
    (Size(390, 844), 1.0, Brightness.light, 0xFF1565C0),
    (Size(320, 568), 2.0, Brightness.dark, 0xFF1565C0),
    (Size(568, 320), 2.0, Brightness.light, 0xFF6B2D5C),
  ]) {
    testWidgets('can be used at $size, ${brightness.name}', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(
        tester,
        window: newWindow(),
        size: size,
        textScale: textScale,
        brightness: brightness,
        color: color,
      );
      await tap(tester, 'settings_button');
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      semantics.dispose();
    });
  }
}
