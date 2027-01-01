import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final decks = soloDecks(catalog: catalog);
  late MemoryAppStorage storage;
  late BotDeckStore store;
  setUp(() => store = BotDeckStore(storage = MemoryAppStorage()));

  Finder key(String name) => find.byKey(ValueKey('corsair_bot_decks_$name'));
  String textOf(WidgetTester tester, String name) =>
      tester.widget<Text>(key(name)).data!;

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await tester.pumpAndSettle();
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    Brightness brightness = .light,
    int seed = 0xFF0E6BA8,
    double textScale = 1,
    bool hasOwnDecks = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      RealmApp(
        key: UniqueKey(),
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Arena', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: Builder(
            builder: (context) => RealmButton(
              key: const ValueKey('open'),
              onPressed: () => showBotDecksDialog(
                context,
                decks: decks,
                store: store,
                catalog: catalog,
                hasOwnDecks: hasOwnDecks,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();
  }

  testWidgets('turns one deck off, and it is still off the next time', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    expect(textOf(tester, 'count'), '7 decks • 7 on');
    await tap(tester, decks.first.id);
    expect(textOf(tester, 'count'), '7 decks • 6 on');
    expect(store.offAmong(decks), {decks.first.id});
    await tap(tester, 'picker_close');
    expect(key('picker'), findsNothing);

    await open(tester);
    expect(textOf(tester, 'count'), '7 decks • 6 on');
    expect(
      tester.getSemantics(key(decks.first.id)),
      isSemantics(hasToggledState: true, isToggled: false),
    );
    await tap(tester, decks.first.id);
    expect(store.offAmong(decks), isEmpty);
    handle.dispose();
  });

  testWidgets('turns all off, or only those that are shown', (tester) async {
    await open(tester);
    await tap(tester, 'all_off');
    expect(textOf(tester, 'hint'), contains('All decks are off'));
    expect(store.offAmong(decks), hasLength(7));

    await tester.enterText(key('search'), 'Tidebreak');
    await tester.pumpAndSettle();
    expect(find.text('Shown on'), findsOneWidget);
    await tap(tester, 'all_on');
    expect(textOf(tester, 'count'), '1 of 7 decks • 1 on');
    expect(textOf(tester, 'hint'), startsWith('Quick Solo Bot plays'));
    expect(store.offAmong(decks), hasLength(6));
  });

  testWidgets('says so if the device has no room', (tester) async {
    storage.isFull = true;
    await open(tester);
    await tap(tester, decks.first.id);
    expect(textOf(tester, 'hint'), contains('no room'));
    expect(textOf(tester, 'count'), '7 decks • 7 on');
  });

  testWidgets('says so if the own decks are missing', (tester) async {
    await open(tester, hasOwnDecks: false);
    expect(textOf(tester, 'hint'), contains('could not be loaded'));
  });

  testWidgets('fits and can be read at each size', (tester) async {
    final handle = tester.ensureSemantics();
    for (final (size, brightness, seed, scale) in const [
      (Size(320, 568), Brightness.light, 0xFF0E6BA8, 1.0),
      (Size(568, 320), Brightness.dark, 0xFF8B2635, 2.0),
      (Size(390, 844), Brightness.dark, 0xFF0E6BA8, 1.0),
      (Size(1920, 1080), Brightness.light, 0xFF8B2635, 1.0),
    ]) {
      await open(
        tester,
        size: size,
        brightness: brightness,
        seed: seed,
        textScale: scale,
      );
      await tap(tester, decks.first.id);
      expect(tester.takeException(), isNull, reason: '$size');
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      expect(
        await controlsOutOfReach(tester.pumpAndSettle),
        isEmpty,
        reason: '$size',
      );
    }
    handle.dispose();
  });
}
