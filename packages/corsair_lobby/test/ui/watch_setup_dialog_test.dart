import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final red = buildStarterDeck(.red);
  final green = buildStarterDeck(.green);

  /// Opens the dialog, and returns the list that its answer goes to.
  Future<List<WatchSetupDraft?>> open(
    WidgetTester tester, {
    CardCatalog? cards,
    List<DeckList> ownDecks = const [],
    DeckList? initialDeck,
    Brightness brightness = .light,
    int color = 0xFF0E6BA8,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final answers = <WatchSetupDraft?>[];
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Arena', primaryColorArgb: color),
        brightness: brightness,
        home: RealmPage(
          child: Builder(
            builder: (context) => Center(
              child: RealmButton(
                onPressed: () async => answers.add(
                  await showWatchSetupDialog(
                    context,
                    catalog: cards ?? catalog,
                    ownDecks: ownDecks,
                    initialDeck: initialDeck,
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return answers;
  }

  Future<void> choose(WidgetTester tester, String field, String option) async {
    await tester.ensureVisible(_key('corsair_watch_setup_$field'));
    await tester.tap(_key('corsair_watch_setup_$field'));
    await tester.pumpAndSettle();
    // A choice of decks has one row for it, and a menu is above its field.
    final row = field.endsWith('_deck')
        ? find.descendant(
            of: _key('corsair_watch_setup_${field}_picker'),
            matching: find.text(option),
          )
        : find.text(option).last;
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester) async {
    await tester.tap(_key('corsair_watch_setup_start_button'));
    await tester.pumpAndSettle();
  }

  testWidgets('begins with the deck of the player and another one', (
    tester,
  ) async {
    final answers = await open(tester, initialDeck: red);
    await start(tester);
    final draft = answers.single!;
    expect(draft.first.deck.name, red.name);
    expect(draft.second.deck.leaderId, isNot(red.leaderId));
    expect(draft.first.difficulty, BotDifficulty.planning);
    expect(draft.second.difficulty, BotDifficulty.planning);
    expect(draft.names.$1, '${red.name} (${red.leaderId})');
  });

  testWidgets('each bot gets its own deck, level, and style', (tester) async {
    final answers = await open(
      tester,
      initialDeck: red,
      ownDecks: [
        DeckList(name: 'Mine', leaderId: red.leaderId, mainDeck: red.mainDeck),
      ],
    );
    await choose(tester, 'first_deck', 'Mine');
    await choose(tester, 'first_style', 'Aggressive');
    await choose(tester, 'second_deck', green.name);
    await choose(tester, 'second_style', 'Careful');
    await choose(tester, 'second_difficulty', 'Novice');
    // Only the strongest has a style.
    expect(_key('corsair_watch_setup_second_style'), findsNothing);
    expect(_key('corsair_watch_setup_first_style'), findsOneWidget);
    await start(tester);
    final WatchSetupDraft(:first, :second) = answers.single!;
    expect(first.deck.name, 'Mine');
    expect(first.difficulty, BotDifficulty.planning);
    expect(first.style, BotStyle.aggressive);
    expect(second.deck.name, green.name);
    expect(second.difficulty, BotDifficulty.novice);
    expect(second.style, BotStyle.balanced);
  });

  testWidgets('both can play the same deck, and are told apart', (
    tester,
  ) async {
    final answers = await open(tester, initialDeck: green);
    await choose(tester, 'second_deck', green.name);
    await start(tester);
    final (first, second) = answers.single!.names;
    expect(first, endsWith('#1'));
    expect(second, endsWith('#2'));
  });

  testWidgets('one deck alone plays itself, and none cannot start', (
    tester,
  ) async {
    CardCatalog only(List<StarterDeck> starters) => CardCatalog.fromManifest(
      CardPackManifest(
        packId: 'example',
        name: 'Example',
        version: '1.0.0',
        cards: starters.isEmpty
            ? const []
            : [for (final pack in catalog.packs) ...pack.cards],
        starterDecks: starters,
      ),
    );
    final one = await open(
      tester,
      cards: only([StarterDeck(id: 'red', deck: red)]),
    );
    await start(tester);
    expect(one.single!.first.deck, one.single!.second.deck);

    await open(tester, cards: only(const []));
    expect(_key('corsair_watch_setup_no_decks'), findsOneWidget);
    await start(tester);
    expect(_key('corsair_watch_setup_dialog'), findsOneWidget);
  });

  testWidgets('cancel gives nothing', (tester) async {
    final answers = await open(tester);
    await tester.tap(_key('corsair_watch_setup_cancel_button'));
    await tester.pumpAndSettle();
    expect(answers, [null]);
  });

  for (final (size, textScale, brightness, color) in const [
    (Size(390, 844), 1.0, Brightness.light, 0xFF0E6BA8),
    (Size(1280, 800), 1.0, Brightness.dark, 0xFF6B2D5C),
    (Size(320, 568), 1.0, Brightness.dark, 0xFF0E6BA8),
    (Size(844, 390), 2.0, Brightness.light, 0xFF6B2D5C),
  ]) {
    testWidgets('fits $size with text x$textScale in ${brightness.name}', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(
        tester,
        size: size,
        textScale: textScale,
        brightness: brightness,
        color: color,
      );
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      handle.dispose();
    });
  }
}
