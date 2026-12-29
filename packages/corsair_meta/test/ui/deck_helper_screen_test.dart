import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_meta/corsair_meta.dart';
import 'package:corsair_meta/src/ui/helper_setup.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

/// Shows a fixed state, and notes what the screen asks for.
class _Fixed extends DeckHelperCubit {
  _Fixed({required super.catalog, required DeckHelperState? state})
    : super(saveDeck: (_) async => null) {
    if (state != null) {
      emit(state);
    }
  }

  final List<String> calls = [];

  @override
  Future<void> help() async => calls.add('help');
  @override
  Future<void> save() async => calls.add('save');
  @override
  void stop() => calls.add('stop');
  @override
  void openNext() => calls.add('next');
  @override
  Future<void> build({String? leaderId, GameFormat? format}) async =>
      calls.add('build $leaderId');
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
  final plain = buildDefaultCorsairCatalog();
  final deck = buildStarterDeck(.red);
  final leaders = [for (final d in plain.starterDecks) d.deck.leaderId];
  final catalog = CardCatalog.fromManifest(
    CardPackManifest.fromJson({
      ...plain.manifest.toJson(),
      'starterDecks': [for (final d in plain.starterDecks) d.toJson()],
      'results': {
        'source': 'Counted in a test.',
        'matchups': [
          [leaders[0], leaders[1], 50, 300],
          [leaders[0], leaders[2], 50, 100],
        ],
        'simulated': [
          [leaders[0], leaders[1], 45, 60],
          [leaders[0], leaders[2], 90, 60],
        ],
      },
    }),
  );
  final ready = (_Fixed(catalog: catalog, state: null)..open(deck)).state;

  final outId = deck.mainDeck.last.cardId;
  final outCount = deck.mainDeck.last.count;
  final inId = plain.manifest.cards
      .firstWhere(
        (card) =>
            card.type != .leader &&
            plain.allowsInDeck(card, plain.require(deck.leaderId)) &&
            deck.mainDeck.every((e) => e.cardId != card.id),
      )
      .id;
  final better = DeckList(
    name: deck.name,
    leaderId: deck.leaderId,
    mainDeck: [
      ...deck.mainDeck.take(deck.mainDeck.length - 1),
      DeckEntry(cardId: inId, count: outCount),
    ],
  );
  MatchupRecord record(int wins) =>
      MatchupRecord(winsGoingFirst: wins, lossesGoingFirst: 100 - wins);

  HelperAdvice advice({
    bool isBetter = true,
    bool wasFilledUp = false,
    BotDifficulty opponents = .planning,
    ImprovementSaving saving = .notYet,
  }) => HelperAdvice(
    start: deck,
    deck: isBetter ? better : deck,
    wasFilledUp: wasFilledUp,
    bot: .planning,
    opponents: [for (final o in ready.included) o.meta],
    saving: saving,
    result: ImproverDone(
      first: deck,
      deck: isBetter ? better : deck,
      gamesPlayed: 4000,
      swaps: [
        if (isBetter)
          DeckSwap(changes: {outId: -outCount, inId: outCount}, gain: 0.081),
      ],
      before: 0.31,
      after: isBetter ? 0.38 : 0.31,
      opponents: opponents,
      gainMargin: isBetter ? 0.035 : 0,
      matchupsBefore: [record(20), record(42)],
      matchupsAfter: isBetter
          ? [record(28), record(49)]
          : [record(20), record(42)],
    ),
  );

  final advised = ready.copyWith(
    keep: {deck.mainDeck.first.cardId},
    avoid: {deck.mainDeck[1].cardId},
    advice: advice,
  );
  final running = ready.copyWith(
    next: () => (deck: buildStarterDeck(.blue), format: null),
    run: () => HelperRun(
      progress: 0.4,
      timeLeft: const Duration(minutes: 3),
      swaps: advice().result.swaps,
      isChecking: false,
    ),
  );

  final opened = <String>[];
  Future<_Fixed> pump(
    WidgetTester tester,
    DeckHelperState? state, {
    Size size = const Size(390, 9000),
    Brightness brightness = .light,
    int brand = 0xFF1D4ED8,
    double textScale = 1,
  }) async {
    opened.clear();
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final cubit = _Fixed(catalog: catalog, state: state);
    addTearDown(cubit.close);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Arena', primaryColorArgb: brand),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider<DeckHelperCubit>.value(
            value: cubit,
            child: DeckHelperScreen(
              art: (_, _, fallback) => fallback,
              onOpenCard: (card) => opened.add(card.id),
              onBack: () => opened.add('back'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return cubit;
  }

  Finder key(String name) => find.byKey(ValueKey(name));

  testWidgets('says what to do without a deck', (tester) async {
    final cubit = await pump(tester, null);
    expect(find.textContaining('Open a deck under Decks'), findsOne);
    await tester.tap(key('corsair_helper_random'));
    expect(cubit.calls, ['build null']);
    await tester.tap(key('corsair_helper_back'));
    expect(opened, ['back']);
  });

  testWidgets('a deck of only a Leader can become another', (tester) async {
    final leader = plain.require(leaders.first);
    final only = DeckList(
      name: leader.nameWithId,
      leaderId: leader.id,
      mainDeck: const [],
    );
    final state = (_Fixed(catalog: catalog, state: null)..open(only)).state;
    final cubit = await pump(tester, state);
    expect(find.text('Build the deck'), findsOne);
    await tester.tap(key('corsair_helper_random'));
    await tester.tap(key('corsair_helper_start'));
    expect(cubit.calls, ['build null', 'help']);
  });

  testWidgets('marks cards, sets the search, and starts it', (tester) async {
    final cubit = await pump(tester, ready);
    final first = deck.mainDeck.first.cardId;
    await tester.tap(key('corsair_helper_keep_$first'));
    await tester.tap(key('corsair_helper_reach_few'));
    await tester.tap(key('corsair_helper_effort_normal'));
    await tester.tap(key('corsair_helper_opponent_${leaders[2]}'));
    await tester.tap(key('corsair_helper_start'));
    expect(cubit.state.keep, {first});
    expect(cubit.state.reach, HelperReach.few);
    expect(cubit.state.effort, MetaEffort.normal);
    expect(cubit.state.included.length, 3);
    expect(cubit.calls, ['help']);
    expect(
      find.textContaining('The bot wins 40 points less with it than people do'),
      findsOne,
    );
    // 5 and 40 points off, where 50% would be right.
    expect(find.textContaining('are off by 23 points'), findsOne);
  });

  testWidgets('can use only owned cards, once there are any', (tester) async {
    await pump(tester, ready);
    expect(find.textContaining('Your card lists are not loaded'), findsOne);
    final none = await pump(tester, ready.copyWith(owned: () => const {}));
    expect(find.textContaining('Enter your cards first'), findsOne);
    await tester.tap(key('corsair_helper_owned'));
    expect(none.state.isOwnedOnly, isFalse);

    final leader = plain.require(leaders.first);
    final only = DeckList(
      name: leader.nameWithId,
      leaderId: leader.id,
      mainDeck: const [],
    );
    final fromLeader = (_Fixed(
      catalog: catalog,
      state: null,
    )..open(only)).state;
    final card = DeckForge(catalog).cardsFor(leader).first;
    final cubit = await pump(
      tester,
      fromLeader.copyWith(owned: () => {card.baseCardId: 2}),
    );
    await tester.tap(key('corsair_helper_owned'));
    await tester.pump();
    expect(cubit.state.isOwnedOnly, isTrue);
    expect(
      find.text(
        'There are 48 cards too few for a whole deck among those you own.',
      ),
      findsOne,
    );
    expect(
      find.text('${leader.nameWithId} is not on your list of owned cards.'),
      findsOne,
    );
    await tester.tap(key('corsair_helper_start'));
    expect(cubit.calls, isEmpty);
    await tester.tap(key('corsair_helper_owned'));
    await tester.pump();
    await tester.tap(key('corsair_helper_start'));
    expect(cubit.calls, ['help']);
  });

  testWidgets('advice with cards that are not owned is not saved', (
    tester,
  ) async {
    for (final (copies, fits) in [(outCount - 1, false), (outCount, true)]) {
      final cubit = await pump(
        tester,
        ready.copyWith(
          advice: advice,
          owned: () => {inId: copies, 'EX01-999': 1},
          isOwnedOnly: true,
        ),
      );
      expect(
        find.textContaining('This advice does not fit'),
        fits ? findsNothing : findsOne,
      );
      await tester.tap(key('corsair_helper_save'));
      expect(cubit.calls, [if (fits) 'save']);
    }
  });

  testWidgets('shows which cards to swap, and what that is worth', (
    tester,
  ) async {
    final cubit = await pump(tester, advised.copyWith(advice: advice));
    expect(
      find.text('The bot wins 38% of its matches instead of 31%'),
      findsOne,
    );
    expect(find.text('The gain of 7 points can be off by 4.'), findsOne);
    expect(find.text('20% → 28%'), findsOne);
    expect(find.text('+$outCount'), findsOne);
    expect(find.text('−$outCount'), findsOne);
    expect(
      find.text(
        '$outCount× ${plain.require(inId).nameWithId} for '
        '$outCount× ${plain.require(outId).nameWithId}: about +8 points',
      ),
      findsOne,
    );
    await tester.tap(key('corsair_helper_avoid_$inId'));
    await tester.pump();
    expect(cubit.state.avoid, contains(inId));
    // Nobody saves by mistake what they just turned down.
    expect(find.textContaining('This advice does not fit'), findsOne);
    await tester.tap(key('corsair_helper_save'));
    expect(cubit.calls, isEmpty);
    await tester.tap(key('corsair_helper_allow_$inId'));
    await tester.pump();
    expect(cubit.state.avoid, isNot(contains(inId)));
    await tester.tap(key('corsair_helper_save'));
    expect(cubit.calls, ['save']);
  });

  testWidgets('is honest when there is nothing better, or little to trust', (
    tester,
  ) async {
    await pump(tester, ready.copyWith(advice: () => advice(isBetter: false)));
    expect(find.textContaining('Nothing clearly better found.'), findsOne);
    expect(key('corsair_helper_save'), findsNothing);

    await pump(
      tester,
      ready.copyWith(advice: () => advice(opponents: .standard)),
    );
    expect(find.textContaining('only the difference counts'), findsOne);

    await pump(
      tester,
      ready.copyWith(advice: () => advice(isBetter: false, wasFilledUp: true)),
    );
    expect(find.textContaining('A first version'), findsOne);
    expect(key('corsair_helper_save'), findsOne);
  });

  test('trusts a simulation more that beats a guess', () {
    expect(
      trustText(error: 0.177, evenError: 0.095),
      contains('don’t take a win rate as a forecast'),
    );
    expect(
      trustText(error: 0.06, evenError: 0.095),
      isNot(contains('forecast')),
    );
  });

  testWidgets('says why it cannot start without opponents', (tester) async {
    final cubit = await pump(tester, ready);
    for (final leader in leaders.take(ready.opponents.length)) {
      if (ready.included.any((o) => o.meta.deck.leaderId == leader)) {
        await tester.tap(key('corsair_helper_opponent_$leader'));
      }
    }
    await tester.pump();
    expect(find.textContaining('Choose at least one deck'), findsOne);
    await tester.tap(key('corsair_helper_start'));
    expect(cubit.calls, isEmpty);
  });

  testWidgets('while it runs, only stopping and the next deck are possible', (
    tester,
  ) async {
    final cubit = await pump(tester, running);
    await tester.tap(
      key('corsair_helper_keep_${deck.mainDeck.first.cardId}'),
      warnIfMissed: false,
    );
    expect(cubit.state.keep, isEmpty);
    expect(key('corsair_helper_start'), findsNothing);
    expect(find.text('Found so far'), findsOne);
    await tester.tap(key('corsair_helper_stop'));
    await tester.tap(key('corsair_helper_next'));
    expect(cubit.calls, ['stop', 'next']);
  });

  testWidgets('a picture opens the whole card', (tester) async {
    await pump(tester, ready, size: const Size(1920, 3000));
    await tester.tap(
      find.bySemanticsLabel(
        RegExp(
          '${RegExp.escape(plain.require(outId).nameWithId)}, show the card',
        ),
      ),
    );
    expect(opened, [outId]);
  });

  for (final (name, state) in [
    ('setup', ready),
    (
      'too few owned cards',
      (_Fixed(catalog: catalog, state: null)..open(
            DeckList(
              name: 'Idea',
              leaderId: deck.leaderId,
              mainDeck: [deck.mainDeck.first],
            ),
          ))
          .state
          .copyWith(owned: () => {'EX01-002': 1}, isOwnedOnly: true),
    ),
    ('advice', advised.copyWith(advice: advice)),
    ('running', running),
  ]) {
    for (final (size, scale) in const [
      (Size(320, 568), 1.0),
      (Size(320, 568), 2.0),
      (Size(667, 375), 2.0),
      (Size(1280, 800), 1.0),
      (Size(1920, 1080), 1.0),
    ]) {
      testWidgets('$name fits $size with text x$scale', (tester) async {
        await pump(tester, state, size: size, textScale: scale);
        expect(tester.takeException(), isNull);
        expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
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
        handle.dispose();
      });
    }
  }
}
