import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_meta/corsair_meta.dart';
import 'package:corsair_meta/src/ui/meta_labels.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

/// Shows a fixed state, and notes what the screen asks for.
class _Fixed extends MetaCubit {
  _Fixed({required super.catalog, required MetaState state})
    : super(saveDeck: (_) async => null) {
    emit(state);
  }

  final List<String> calls = [];

  @override
  Future<void> simulate({bool improved = false}) async =>
      calls.add(improved ? 'simulate improved' : 'simulate');
  @override
  Future<void> improve(String id) async => calls.add('improve $id');
  @override
  Future<void> improveAll() async => calls.add('improve all');
  @override
  Future<void> save(DeckImprovement improvement) async =>
      calls.add('save ${improvement.id}');
  @override
  void stop() => calls.add('stop');
}

Future<void> _loadFonts() async {
  final loader = FontLoader(RealmTexts.sans);
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    loader.addFont(
      rootBundle.load('packages/realm_ui/fonts/RealmSans-$weight.ttf'),
    );
  }
  await loader.load();
}

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final decks = [
    MetaCandidate(id: 'red', deck: buildStarterDeck(.red), weight: 2),
    MetaCandidate(id: 'blue', deck: buildStarterDeck(.blue)),
    MetaCandidate(id: 'tides', deck: buildEx02StarterDeck()),
  ];

  const weak = MatchupRecord(
    winsGoingFirst: 20,
    lossesGoingFirst: 80,
    winsGoingSecond: 10,
    lossesGoingSecond: 90,
    totalTurns: 2400,
  );
  const even = MatchupRecord(
    winsGoingFirst: 50,
    lossesGoingFirst: 50,
    winsGoingSecond: 50,
    lossesGoingSecond: 50,
    totalTurns: 2000,
  );
  final report = MetaReport(
    decks: [for (final d in decks) MetaDeck(deck: d.deck, weight: d.weight)],
    records: [
      const [MatchupRecord(), weak, even],
      [weak.reversed, const MatchupRecord(), even],
      const [even, even, MatchupRecord()],
    ],
    gamesPerMatchup: 200,
  );
  final before = buildEx02StarterDeck();
  final after = DeckList(
    name: 'Tidebreak Wayfarers (improved)',
    leaderId: before.leaderId,
    mainDeck: [
      const DeckEntry(cardId: 'EX01-013', count: 4),
      ...before.mainDeck.skip(1),
    ],
  );
  final improvements = [
    DeckImprovement(
      id: 'tides',
      before: before,
      after: after,
      winRateBefore: 0.34,
      winRateAfter: 0.63,
      margin: 0.045,
    ),
    DeckImprovement(
      id: 'blue',
      before: decks[1].deck,
      after: decks[1].deck,
      winRateBefore: 0.72,
      winRateAfter: 0.72,
      margin: 0,
    ),
  ];
  final full = MetaState(
    decks: decks,
    report: report,
    improvements: improvements,
  );
  final improving = full.copyWith(
    job: const MetaImproving(
      gamesPlayed: 500,
      totalGames: 5000,
      timeLeft: Duration(minutes: 3),
      deckName: 'Crimson Fleet Starter',
      isChecking: false,
    ),
  );
  final simulating = full.copyWith(
    job: const MetaSimulating(gamesPlayed: 10, totalGames: 600, timeLeft: null),
  );

  Future<_Fixed> pump(
    WidgetTester tester,
    MetaState state, {
    Size size = const Size(390, 6000),
    Brightness brightness = .light,
    int brand = 0xFF1D4ED8,
    double textScale = 1,
    CardCatalog? cards,
  }) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final cubit = _Fixed(catalog: cards ?? catalog, state: state);
    addTearDown(cubit.close);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Arena', primaryColorArgb: brand),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider<MetaCubit>.value(
            value: cubit,
            child: const MetaScreen(),
          ),
        ),
      ),
    );
    await tester.pump();
    return cubit;
  }

  Finder key(String name) => find.byKey(ValueKey(name));

  testWidgets('chooses decks and starts a simulation', (tester) async {
    final cubit = await pump(tester, MetaState(decks: decks));
    await tester.tap(key('corsair_meta_games_1000'));
    await tester.tap(key('corsair_meta_players_quick'));
    await tester.tap(key('corsair_meta_include_blue'));
    await tester.pump();
    expect(cubit.state.players, MetaPlayers.quick);
    expect(cubit.state.gamesPerMatchup, 1000);
    expect(cubit.state.included.length, 2);
    expect(key('corsair_meta_weight_blue'), findsNothing);

    await tester.tap(key('corsair_meta_weight_red'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share 5'));
    await tester.pumpAndSettle();
    expect(cubit.state.decks.first.weight, 5);

    await tester.tap(key('corsair_meta_simulate'));
    expect(cubit.calls, ['simulate']);

    await tester.tap(key('corsair_meta_include_red'));
    await tester.pump();
    expect(find.text('Choose at least two decks.'), findsOneWidget);
    await tester.tap(key('corsair_meta_simulate'));
    await tester.tap(key('corsair_meta_improve'));
    expect(cubit.calls, ['simulate']);
  });

  testWidgets('a wide screen has the decks beside what runs', (tester) async {
    await pump(tester, full, size: const Size(1824, 6000));
    Rect at(String name) => tester.getRect(key(name));
    final simulate = at('corsair_meta_simulate');
    final red = at('corsair_meta_include_red');
    expect(at('corsair_meta_improve').top, greaterThan(simulate.bottom));
    expect(at('corsair_meta_improve').left, simulate.left);
    expect(red.left, greaterThan(simulate.right));
    expect(red.top, lessThan(simulate.top));
    // Several decks share a row.
    expect(at('corsair_meta_include_tides').top, red.top);
    expect(at('corsair_meta_table').top, greaterThan(red.bottom));
    expect(at('corsair_meta_table').left, greaterThan(simulate.right));
  });

  testWidgets('the cards of an improvement can be looked at', (tester) async {
    await pump(tester, full);
    final mentioned = [
      for (final mention in tester.widgetList<CardMention>(
        find.byType(CardMention),
      ))
        (mention.card!.id, mention.opens),
    ];
    expect(mentioned, [
      ('EX01-013', true),
      (before.mainDeck.first.cardId, true),
    ]);
    expect(find.byType(CardMentionPage), findsOne);
  });

  testWidgets('choices stay when the window gets narrow', (tester) async {
    final cubit = await pump(tester, full, size: const Size(1824, 6000));
    await tester.tap(key('corsair_meta_cell_0_2'));
    await tester.tap(key('corsair_meta_improve_deck'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sapphire Guild Starter').last);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(700, 6000);
    await tester.pumpAndSettle();
    expect(key('corsair_meta_matchup'), findsOne);
    await tester.tap(key('corsair_meta_improve'));
    expect(cubit.calls, ['improve blue']);
  });

  testWidgets('a phone has one column, with the decks last', (tester) async {
    await pump(tester, full);
    double top(String name) => tester.getTopLeft(key(name)).dy;
    expect(
      top('corsair_meta_table'),
      greaterThan(top('corsair_meta_simulate')),
    );
    expect(top('corsair_meta_improve'), greaterThan(top('corsair_meta_table')));
    expect(
      top('corsair_meta_include_red'),
      greaterThan(top('corsair_meta_simulate_improved')),
    );
    expect(
      top('corsair_meta_include_blue'),
      greaterThan(top('corsair_meta_include_red')),
    );
  });

  testWidgets('ranks decks and explains a matchup', (tester) async {
    await pump(tester, full);
    // Blue: 85% against red, which counts twice, and even with the rest.
    expect(find.text('1. Sapphire Guild Starter'), findsOneWidget);
    expect(find.text('68%'), findsOneWidget);
    await tester.tap(key('corsair_meta_cell_0_2'));
    await tester.pump();
    final details = find.descendant(
      of: key('corsair_meta_matchup'),
      matching: find.byType(Text),
    );
    final texts = tester.widgetList<Text>(details).map((t) => t.data).join(' ');
    expect(
      texts,
      'Sapphire Guild Starter against Crimson Fleet Starter '
      'Wins 85% of 200 matches. With many more, the computer would most '
      'likely win between 79% and 89%. '
      '90% when it goes first, 80% when it goes second. A match takes 12 '
      'turns.',
    );
  });

  testWidgets('shows how people did with the same Leaders', (tester) async {
    final blue = decks[1].deck.leaderId;
    final red = decks[0].deck.leaderId;
    final known = CardCatalog.fromManifest(
      CardPackManifest.fromJson({
        ...catalog.manifest.toJson(),
        'results': {
          'source': 'Counted in a test.',
          'matchups': [
            [red, blue, 41.2, 817],
          ],
        },
      }),
    );
    await pump(tester, full, cards: known);
    // Only the details have them.
    expect(find.textContaining('Counted in a test.'), findsNothing);
    expect(find.textContaining('Real'), findsNothing);
    await tester.tap(key('corsair_meta_cell_0_2'));
    await tester.pump();
    expect(
      find.text(
        'People win 59% of 817 real matches between these Leaders, with all '
        'kinds of decks. Trust that more than the computer. '
        'Counted in a test.',
      ),
      findsOne,
    );
    await tester.tap(key('corsair_meta_cell_0_1'));
    await tester.pump();
    expect(find.textContaining('real matches'), findsNothing);
  });

  testWidgets('names Leaders in the table and shows both turn orders', (
    tester,
  ) async {
    await pump(tester, full);
    Finder inTable(String text) => find.descendant(
      of: key('corsair_meta_table'),
      matching: find.text(text),
    );
    final leader = catalog.require(decks[1].deck.leaderId);
    expect(inTable(shortLeaderName(leader.name)), findsOne);
    expect(inTable(leader.printedId), findsOne);
    Finder inCell(String text) => find.descendant(
      of: key('corsair_meta_cell_0_2'),
      matching: find.text(text),
    );
    expect(inCell('90%'), findsOne);
    expect(inCell('80%'), findsOne);
    // Above the line is going first, as the corner of the table says.
    expect(
      tester.getCenter(inCell('90%')).dy,
      lessThan(tester.getCenter(inCell('80%')).dy),
    );
    expect(
      tester.getCenter(find.text('1st')).dy,
      lessThan(tester.getCenter(find.text('2nd')).dy),
    );
    Color? inkOf(Finder text) => tester.widget<Text>(text).style?.color;
    final colors = tester.element(key('corsair_meta_table')).colors;
    expect(inkOf(inCell('90%')), colors.onLeafSoft);
    // Half of the matches is not more than half.
    final even = find.descendant(
      of: key('corsair_meta_cell_0_1'),
      matching: find.text('50%'),
    );
    expect(inkOf(even.first), colors.onEmberSoft);
    // Red counts twice: (2 * 90% + 50%) / 3.
    expect(find.text('Going first 77%'), findsOne);
    expect(find.text('Going second 70%'), findsOne);
    expect(
      find.text('The player who goes first wins 52% of all matches.'),
      findsOne,
    );
  });

  testWidgets('numbers decks that share a Leader', (tester) async {
    final red = decks.first.deck;
    final twins = MetaReport(
      decks: [
        MetaDeck(deck: red),
        MetaDeck(deck: red),
        MetaDeck(deck: before),
      ],
      records: List.filled(3, List.filled(3, const MatchupRecord())),
      gamesPerMatchup: 200,
    );
    await pump(tester, full.copyWith(report: () => twins));
    final number = catalog.require(red.leaderId).printedId;
    final other = catalog.require(before.leaderId).printedId;
    Finder inTable(String text) => find.descendant(
      of: key('corsair_meta_table'),
      matching: find.text(text),
    );
    expect(inTable('1. $number'), findsOne);
    expect(inTable('2. $number'), findsOne);
    expect(inTable(other), findsOne);
    // No matches yet.
    expect(find.text('Going first –'), findsNWidgets(3));
    expect(find.textContaining('The player who goes first'), findsNothing);
  });

  test('shortens the names of Leaders', () {
    expect(shortLeaderName('Captain Vael, Crimson Vanguard'), 'Captain Vael');
    expect(shortLeaderName('Ann.B.Example'), 'Example');
    expect(shortLeaderName('Mr.7'), 'Mr.7');
    expect(shortLeaderName('Mr. Example'), 'Mr. Example');
    expect(shortLeaderName('Example & Co.'), 'Example & Co.');
  });

  testWidgets('improves a deck, or all, and saves what was found', (
    tester,
  ) async {
    final cubit = await pump(tester, full);
    await tester.tap(key('corsair_meta_improve'));
    await tester.tap(key('corsair_meta_improve_deck'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sapphire Guild Starter').last);
    await tester.pumpAndSettle();
    await tester.tap(key('corsair_meta_improve'));
    await tester.tap(key('corsair_meta_save_tides'));
    await tester.tap(key('corsair_meta_simulate_improved'));
    expect(cubit.calls, [
      'improve all',
      'improve blue',
      'save tides',
      'simulate improved',
    ]);
    expect(
      find.text(
        'Wins 63% of its matches instead of 34%. The gain can be off by '
        'up to 5 points.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('No better build found.'), findsOneWidget);
    expect(
      find.text('+4 ${catalog.require('EX01-013').name} (EX01-013)'),
      findsOneWidget,
    );
    expect(key('corsair_meta_save_blue'), findsNothing);
  });

  testWidgets('says when a deck only had a chance against weak players', (
    tester,
  ) async {
    await pump(tester, full);
    expect(find.textContaining('only the difference counts'), findsNothing);
    final weak = DeckImprovement(
      id: 'tides',
      before: before,
      after: after,
      winRateBefore: 0.34,
      winRateAfter: 0.63,
      margin: 0.045,
      isAgainstWeakPlayers: true,
    ).withSaving(.failed);
    await pump(tester, full.copyWith(improvements: [weak]));
    expect(find.textContaining('only the difference counts'), findsOne);
  });

  testWidgets('copies the changes of a deck as lines', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    await pump(tester, full);
    final added = catalog.require('EX01-013').nameWithId;
    final removed = catalog.require(before.mainDeck.first.cardId).nameWithId;
    final start = tester.getTopLeft(find.text('+4 $added'));
    final end = tester.getBottomRight(find.text('−4 $removed'));
    final mouse = await tester.startGesture(start, kind: .mouse);
    await tester.pump();
    await mouse.moveTo(end);
    await tester.pump();
    await mouse.up();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(copied, '+4 $added\n−4 $removed');
  });

  testWidgets('offers improved decks only if one of them takes part', (
    tester,
  ) async {
    await pump(
      tester,
      full.copyWith(
        decks: [
          for (final d in decks)
            if (d.id == 'tides') d.copyWith(isIncluded: false) else d,
        ],
      ),
    );
    expect(key('corsair_meta_save_tides'), findsOneWidget);
    expect(key('corsair_meta_simulate_improved'), findsNothing);
  });

  testWidgets('while something runs, only stopping is possible', (
    tester,
  ) async {
    for (final state in [improving, simulating]) {
      final cubit = await pump(tester, state);
      await tester.tap(key('corsair_meta_include_red'));
      await tester.tap(key('corsair_meta_simulate_improved'));
      await tester.tap(key('corsair_meta_stop'));
      expect(cubit.calls, ['stop']);
      expect(cubit.state.included.length, 3);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('says when a run broke off, and when there are no decks', (
    tester,
  ) async {
    await pump(tester, MetaState(hasFailed: true));
    expect(find.textContaining('The run broke off'), findsOneWidget);
    expect(find.textContaining('No playable decks yet'), findsOneWidget);
  });

  for (final (name, state) in [
    ('results', full),
    ('improving', improving),
    ('simulating', simulating),
  ]) {
    for (final (size, scale) in const [
      (Size(320, 568), 1.0),
      (Size(320, 568), 2.0),
      (Size(667, 375), 2.0),
      (Size(1000, 700), 1.0),
      (Size(1280, 800), 1.0),
      (Size(1920, 1080), 2.0),
    ]) {
      testWidgets('$name fits $size with text x$scale', (tester) async {
        await pump(tester, state, size: size, textScale: scale);
        await tester.drag(key('corsair_meta_screen'), const Offset(0, -9000));
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }

    for (final (brightness, brand) in const [
      (Brightness.light, 0xFF1D4ED8),
      (Brightness.dark, 0xFFB45309),
    ]) {
      testWidgets('$name is accessible in ${brightness.name}', (tester) async {
        final handle = tester.ensureSemantics();
        await pump(tester, state, brightness: brightness, brand: brand);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(
          find.semantics.byLabel(
            'Sapphire Guild Starter against Crimson Fleet Starter: 85%, '
            'going first 90%, going second 80%',
          ),
          findsOne,
        );
        handle.dispose();
      });
    }
  }
}
