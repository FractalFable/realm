import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/card_preview.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

final _preview = _key('corsair_card_preview');

/// The middle of [part] in the text on screen that has it.
Offset _middleOf(WidgetTester tester, String part, {Finder? within}) {
  final text = tester.renderObject<RenderParagraph>(
    find.descendant(
      of: (within ?? find.textContaining(part)).first,
      matching: find.byType(RichText),
      matchRoot: true,
    ),
  );
  final start = text.text.toPlainText().indexOf(part);
  final box = text
      .getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: start + part.length),
      )
      .first;
  return text.localToGlobal(box.toRect().center);
}

Map<String, TextStyle?> _stylesOf(WidgetTester tester, String text) {
  final styles = <String, TextStyle?>{};
  tester.widget<Text>(find.text(text)).textSpan!.visitChildren((span) {
    if (span is TextSpan && span.text != null) styles[span.text!] = span.style;
    return true;
  });
  return styles;
}

void main() {
  final catalog = buildStarterCatalog();
  final cards = catalog.byId.values.toList();
  final leader = cards.firstWhere((card) => card.type == .leader);
  final [one, two, ...] = [
    for (final card in cards)
      if (card.type == .character) card,
  ];

  Future<void> pump(
    WidgetTester tester,
    List<GameLogEntry> entries, {
    PlayerSeat? viewerSeat = .p1,
    String p2Handle = 'Beta',
    double width = 320,
    CardCatalog? from,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: CardPreviewHost(
            child: Align(
              alignment: .centerRight,
              child: SizedBox(
                width: width,
                child: ActionLogSheet(
                  entries: entries,
                  p1Handle: 'Alpha',
                  p2Handle: p2Handle,
                  words: const GameWords(),
                  viewerSeat: viewerSeat,
                  cards: LogCards(catalog: from ?? catalog),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  GameLogEntry entry(String message, {List<String> targets = const []}) =>
      GameLogEntry(
        sequence: 1,
        turnNumber: 1,
        actor: .p1,
        type: 'attackDeclared',
        kind: 'attack',
        targetInstanceIds: targets,
        message: message,
      );

  Future<TestGesture> mouseOf(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    return mouse;
  }

  Future<void> rest(WidgetTester tester) async {
    await tester.pump(CardPreviewHost.delay);
    await tester.pump();
  }

  for (final (brightness, seed) in const [
    (Brightness.light, 0xFF6B2D5C),
    (Brightness.dark, 0xFF1D4ED8),
  ]) {
    testWidgets('each kind of word has its look in ${brightness.name}', (
      tester,
    ) async {
      await pump(
        tester,
        [
          entry(
            "P1 attacked P2's ${one.name} (${one.id}, 5000) with "
            '${two.nameWithId} for 2 and used [On Play] of [Nobody].',
            targets: ['x'],
          ),
        ],
        brightness: brightness,
        seed: seed,
      );
      final colors = RealmStyle.of(
        tester.element(_key('corsair_action_log_sheet')),
      ).colors;
      // The words themselves are as they were.
      final styles = _stylesOf(
        tester,
        "You attacked Beta's ${one.name} (${one.id}, 5000) with "
        '${two.nameWithId} for 2 and used [On Play] of [Nobody].',
      );
      expect(styles['You']!.color, colors.leaf);
      expect(styles['Beta']!.color, colors.ember);
      for (final name in [one.name, two.name]) {
        expect(styles[name]!.color, colors.brand);
        expect(styles[name]!.fontWeight, FontWeight.w700);
      }
      expect(styles[' (${one.id}']!.color, colors.inkSoft);
      expect(styles['5000']!.fontWeight, FontWeight.w700);
      expect(styles['2']!.fontWeight, FontWeight.w700);
      expect(styles['On Play']!.backgroundColor, isNotNull);
      expect(styles[' of [Nobody].'], isNull);
      // Whom it is about is in the sentence.
      expect(find.text('Attack · #1'), findsOneWidget);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }

  testWidgets('the colors of the players follow the reader', (tester) async {
    for (final (viewer, mine, theirs) in [
      (PlayerSeat.p1, 'You', 'Beta'),
      (PlayerSeat.p2, 'you', 'Alpha'),
      (null, 'Alpha', 'Beta'),
    ]) {
      await pump(tester, [entry('P1 attacked P2.')], viewerSeat: viewer);
      final colors = RealmStyle.of(
        tester.element(_key('corsair_action_log_sheet')),
      ).colors;
      final styles = _stylesOf(tester, switch (viewer) {
        .p1 => 'You attacked Beta.',
        .p2 => 'Alpha attacked you.',
        null => 'Alpha attacked Beta.',
      });
      expect(styles[mine]!.color, colors.leaf);
      expect(styles[theirs]!.color, colors.ember);
    }
  });

  testWidgets('a card gets large while the mouse rests on its name', (
    tester,
  ) async {
    await pump(tester, [
      entry('P1 played ${one.nameWithId} and ${two.name} (${two.id}, 5000).'),
    ]);
    final mouse = await mouseOf(tester);
    await mouse.moveTo(_middleOf(tester, 'played'));
    await rest(tester);
    expect(_preview, findsNothing);

    await mouse.moveTo(_middleOf(tester, one.name));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_preview, findsNothing);
    await rest(tester);
    expect(tester.widget<CardPreview>(_preview).card.definition, one);
    // The log stays in sight.
    expect(
      tester.getRect(_preview).right,
      lessThanOrEqualTo(tester.getRect(_key('corsair_action_log_list')).left),
    );
    expect(
      const Rect.fromLTWH(
        0,
        0,
        1400,
        900,
      ).contains(tester.getRect(_preview).topLeft),
      isTrue,
    );

    // Its number belongs to the name, so nothing flickers on the way.
    await mouse.moveTo(_middleOf(tester, one.id));
    await tester.pump();
    expect(_preview, findsOneWidget);

    // The next name needs no wait.
    await mouse.moveTo(_middleOf(tester, '5000'));
    await tester.pump(CardPreviewHost.nextDelay);
    await tester.pump();
    expect(tester.widget<CardPreview>(_preview).card.definition, two);

    await mouse.moveTo(_middleOf(tester, 'played'));
    await tester.pump();
    expect(_preview, findsNothing);
    await rest(tester);
    expect(_preview, findsNothing);
  });

  testWidgets('new entries leave the large card, and it goes with its row', (
    tester,
  ) async {
    final first = entry('P1 played ${one.nameWithId}.');
    await pump(tester, [first]);
    final mouse = await mouseOf(tester);
    await mouse.moveTo(_middleOf(tester, one.name));
    await rest(tester);
    expect(_preview, findsOneWidget);
    await pump(tester, [first, entry('P2 played ${two.nameWithId}.')]);
    expect(tester.widget<CardPreview>(_preview).card.definition, one);
    await pump(tester, const []);
    expect(_preview, findsNothing);
  });

  testWidgets('an opponent with the name of a card shows it, too', (
    tester,
  ) async {
    await pump(tester, [
      entry("P2's ${one.nameWithId} attacked."),
    ], p2Handle: leader.nameWithId);
    final styles = _stylesOf(
      tester,
      "${leader.nameWithId}'s ${one.nameWithId} attacked.",
    );
    final colors = RealmStyle.of(
      tester.element(_key('corsair_action_log_sheet')),
    ).colors;
    expect(styles[leader.name]!.color, colors.ember);
    expect(styles[one.name]!.color, colors.brand);
    final mouse = await mouseOf(tester);
    await mouse.moveTo(_middleOf(tester, leader.name));
    await rest(tester);
    expect(tester.widget<CardPreview>(_preview).card.definition, leader);
  });

  testWidgets('a bot that is called after its deck shows its Leader', (
    tester,
  ) async {
    final handle = 'My Red Deck (${leader.id})';
    await pump(tester, [entry('P2 drew 1 card.')], p2Handle: handle);
    expect(_stylesOf(tester, '$handle drew 1 card.'), contains('My Red Deck'));
    final mouse = await mouseOf(tester);
    await mouse.moveTo(_middleOf(tester, 'My Red'));
    await rest(tester);
    expect(tester.widget<CardPreview>(_preview).card.definition, leader);
  });

  testWidgets('any name of a player is shown as it is', (tester) async {
    for (final handle in [
      'Zed(${leader.id})',
      '(${leader.id})',
      ' (${leader.id})',
      'Zed  (${leader.id})',
      '${leader.nameWithId} (Bot)',
    ]) {
      await pump(tester, [entry("P2's card left.")], p2Handle: handle);
      expect(tester.takeException(), isNull);
      expect(find.text("$handle's card left."), findsOneWidget);
    }
  });

  testWidgets('a card that is not known is plain text', (tester) async {
    await pump(tester, [entry('P1 played Nobody (ZZ99-999).')]);
    expect(find.text('You played Nobody (ZZ99-999).'), findsOneWidget);
    final mouse = await mouseOf(tester);
    await mouse.moveTo(_middleOf(tester, 'Nobody'));
    await rest(tester);
    expect(_preview, findsNothing);
  });

  test('tells a card from the same one with upgrades', () async {
    final cubit = TableCubit(catalog: catalog);
    addTearDown(cubit.close);
    await cubit.startGoldfish(playerDeck: buildStarterDeck(.red), seed: 5);
    final match = (cubit.state as TableActive).projectedState;
    final own = catalog.require(match.p1.leader.cardId);
    final better = upgradedCard(own, [standardUpgrades.first]);
    final both = CardCatalog.merge([
      ...catalog.packs,
      CardPackManifest(
        packId: 'example-voyage',
        name: 'Example',
        version: '1',
        cards: [better],
      ),
    ]);
    // The match has the plain one.
    final about = entry('', targets: [match.p1.leader.instanceId]);
    CardDefinition? find(CardCatalog catalog, ProjectedGameState? match) =>
        LogCards(
          catalog: catalog,
          match: match,
        ).find(own.printedId, 'P1 played ${own.name} ', about);
    expect(find(both, match)!.id, own.id);
    expect(find(both, null)!.id, own.id);
    final json = match.toJson();
    final board = {...json['p1']! as Map<String, Object?>};
    board['leader'] = {
      ...board['leader']! as Map<String, Object?>,
      'cardId': better.id,
    };
    final voyage = ProjectedGameState.fromJson({...json, 'p1': board});
    expect(find(both, voyage)!.id, better.id);
    // Another name with the same number is no match.
    expect(
      LogCards(catalog: both).find(own.printedId, 'P1 played X ', about),
      isNull,
    );
  });

  for (final size in const [Size(1440, 900), Size(1000, 700), Size(390, 844)]) {
    testWidgets('names in the log of a match show their cards at $size', (
      tester,
    ) async {
      final cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);
      await cubit.startGoldfish(playerDeck: buildStarterDeck(.red), seed: 5);
      await cubit.submitAction(const ChooseTurnOrderAction(goFirst: true));
      await cubit.submitAction(const MulliganAction(keepHand: true));
      for (var i = 0; i < 4; i++) {
        await cubit.endTurn();
      }
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF6B2D5C,
          ),
          home: BlocProvider.value(
            value: cubit,
            child: const GameTableScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(_key('corsair_combat_log'));
      await tester.pumpAndSettle();
      final active = cubit.state as TableActive;
      // The newest entry in sight that names a card.
      final (text, id) =
          [
            for (final entry in active.projectedState.log.reversed)
              if (RegExp(r'\(([^()\s]+-\d+)\)').firstMatch(entry.message)
                  case final match?)
                (
                  entry.textFor(
                    p1Handle: active.p1Handle,
                    p2Handle: active.p2Handle,
                    you: active.ownSeat,
                  ),
                  match[1]!,
                ),
          ].firstWhere(
            (named) => find.text(named.$1).hitTestable().evaluate().isNotEmpty,
          );
      expect(text, contains(id));
      // Its first line can be above what is in sight.
      await tester.ensureVisible(find.text(text).first);
      await tester.pumpAndSettle();
      final mouse = await mouseOf(tester);
      final name = '${catalog.require(id).name} ';
      expect(
        tester
            .getRect(_key('corsair_action_log_list'))
            .contains(_middleOf(tester, name, within: find.text(text))),
        isTrue,
      );
      await mouse.moveTo(_middleOf(tester, name, within: find.text(text)));
      await rest(tester);
      expect(tester.takeException(), isNull);
      expect(_preview, findsOneWidget);
      expect(tester.widget<CardPreview>(_preview).card.definition.id, id);
      final large = tester.getRect(_preview);
      expect((Offset.zero & size).expandToInclude(large), Offset.zero & size);
    });
  }
}
