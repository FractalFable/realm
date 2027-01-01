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
  Future<List<BothSidesSetupDraft?>> open(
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
    final answers = <BothSidesSetupDraft?>[];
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
                  await showBothSidesSetupDialog(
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
    await tester.ensureVisible(_key('corsair_both_setup_$field'));
    await tester.tap(_key('corsair_both_setup_$field'));
    await tester.pumpAndSettle();
    // A choice of decks has one row for it, and a menu is above its field.
    final row = field.endsWith('_deck')
        ? find.descendant(
            of: _key('corsair_both_setup_${field}_picker'),
            matching: find.text(option),
          )
        : find.text(option).last;
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester) async {
    await tester.tap(_key('corsair_both_setup_start_button'));
    await tester.pumpAndSettle();
  }

  testWidgets('begins with the deck of the player and another one', (
    tester,
  ) async {
    final answers = await open(tester, initialDeck: red);
    await start(tester);
    final draft = answers.single!;
    expect(draft.first.name, red.name);
    expect(draft.second.leaderId, isNot(red.leaderId));
    expect(draft.names.$1, '${red.name} (${red.leaderId})');
  });

  testWidgets('each side gets its own deck, with its Leader named', (
    tester,
  ) async {
    final answers = await open(
      tester,
      initialDeck: red,
      ownDecks: [
        DeckList(name: 'Mine', leaderId: red.leaderId, mainDeck: red.mainDeck),
      ],
    );
    await choose(tester, 'first_deck', 'Mine');
    await choose(tester, 'second_deck', green.name);
    for (final (side, deck) in [('first', red), ('second', green)]) {
      expect(
        tester.widget<Text>(_key('corsair_both_setup_${side}_leader')).data,
        catalog.require(deck.leaderId).nameWithId,
      );
    }
    await start(tester);
    final BothSidesSetupDraft(:first, :second) = answers.single!;
    expect(first.name, 'Mine');
    expect(second.name, green.name);
  });

  testWidgets('both can have the same deck, and are told apart', (
    tester,
  ) async {
    final answers = await open(tester, initialDeck: green);
    await choose(tester, 'second_deck', green.name);
    await start(tester);
    final (first, second) = answers.single!.names;
    expect(first, endsWith('#1'));
    expect(second, endsWith('#2'));
  });

  testWidgets('finds a deck by its Leader, and keeps the old one on Cancel', (
    tester,
  ) async {
    final answers = await open(tester, initialDeck: red);
    const field = 'corsair_both_setup_second_deck';
    await tester.tap(_key(field));
    await tester.pumpAndSettle();
    await tester.enterText(_key('${field}_search'), green.leaderId);
    await tester.pumpAndSettle();
    expect(find.text(green.name), findsOneWidget);
    expect(find.text(red.name), findsNothing);
    await tester.tap(_key('${field}_picker_close'));
    await tester.pumpAndSettle();
    await start(tester);
    expect(answers.single!.second.name, isNot(green.name));

    await open(tester, initialDeck: red);
    await tester.tap(_key(field));
    await tester.pumpAndSettle();
    await tester.tap(_key('${field}_color_green'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(green.name));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(_key('corsair_both_setup_second_leader')).data,
      catalog.require(green.leaderId).nameWithId,
    );
  });

  testWidgets('marks the decks of the player, with the number of the Leader', (
    tester,
  ) async {
    await open(
      tester,
      ownDecks: [
        DeckList(name: 'Mine', leaderId: red.leaderId, mainDeck: red.mainDeck),
      ],
    );
    const field = 'corsair_both_setup_first_deck';
    await tester.tap(_key(field));
    await tester.pumpAndSettle();
    Finder inRow(int index, Finder what) =>
        find.descendant(of: _key('${field}_$index'), matching: what);
    expect(inRow(0, find.text('Mine')), findsOneWidget);
    expect(inRow(0, find.text('Your deck')), findsOneWidget);
    expect(
      inRow(0, find.textContaining(red.leaderId, findRichText: true)),
      findsOneWidget,
    );
    expect(inRow(1, find.byType(RealmTag)), findsNothing);
  });

  testWidgets('the decks fit a small phone with large text', (tester) async {
    await open(
      tester,
      ownDecks: [
        DeckList(name: 'Mine', leaderId: red.leaderId, mainDeck: red.mainDeck),
      ],
      size: const Size(320, 568),
      textScale: 2,
    );
    final field = _key('corsair_both_setup_first_deck');
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(find.text('Your deck'), findsWidgets);
    expect(tester.takeException(), isNull);
    expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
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
    expect(one.single!.first, one.single!.second);

    await open(tester, cards: only(const []));
    expect(_key('corsair_both_setup_no_decks'), findsOneWidget);
    await start(tester);
    expect(_key('corsair_both_setup_dialog'), findsOneWidget);
  });

  testWidgets('cancel gives nothing', (tester) async {
    final answers = await open(tester);
    await tester.tap(_key('corsair_both_setup_cancel_button'));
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
