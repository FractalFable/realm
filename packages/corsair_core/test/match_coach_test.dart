import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final engine = GameEngine(catalog);
  final (red, blue) = (buildStarterDeck(.red), buildStarterDeck(.blue));

  /// All moments of a match between two bots, and its record.
  (List<GameState>, ReplayRecord) play(int seed, {int most = 400}) {
    var state = engine
        .createMatch(matchId: 'm', p1Deck: red, p2Deck: blue, seed: seed)
        .valueOrNull!;
    final states = [state];
    final actions = <ReplayActionEntry>[];
    while (!state.isGameOver && actions.length < most) {
      final seat = state.waitsFor!;
      final action = SoloBot(catalog).chooseAction(state, seat);
      state = engine.applyAction(state, seat, action).valueOrNull!;
      states.add(state);
      actions.add(
        ReplayActionEntry(seq: state.sequence, actor: seat, action: action),
      );
    }
    return (
      states,
      ReplayRecord(
        matchId: 'm',
        packVersion: '1',
        seed: seed,
        p1Deck: red,
        p2Deck: blue,
        actions: actions,
      ),
    );
  }

  ReplayRecord upTo(ReplayRecord record, int step) => ReplayRecord(
    matchId: record.matchId,
    packVersion: record.packVersion,
    seed: record.seed,
    p1Deck: record.p1Deck,
    p2Deck: record.p2Deck,
    actions: record.actions.take(step).toList(),
  );

  group('against a person', () {
    /// [state] as it would be if the opponent of [seat] had only [cardId] in the
    /// places that [seat] can't see.
    GameState withOnly(String cardId, GameState state, PlayerSeat seat) {
      final board = state.boardOf(seat.opponent);
      List<CardInstance> only(List<CardInstance> place) => [
        for (final card in place)
          if (card.faceUp)
            card
          else
            CardInstance(instanceId: card.instanceId, cardId: cardId),
      ];
      return state
          .withBoard(
            seat.opponent,
            board.copyWith(
              hand: only(board.hand),
              deck: only(board.deck),
              life: only(board.life),
            ),
          )
          .copyWith(rngState: 99);
    }

    test('the advice tells nothing about the deck of the opponent', () {
      final (states, _) = play(4);
      var compared = 0;
      for (var i = 3; i < states.length - 1; i += 9) {
        final state = states[i];
        final seat = state.waitsFor!;
        final other = withOnly(
          (seat == .p1 ? red : blue).mainDeck.first.cardId,
          state,
          seat,
        );
        CoachAdvice? ask(GameState state) =>
            MatchCoach(catalog).advise(state, seat, guessesDeck: true);
        final advice = ask(state);
        expect(ask(other)?.toJson(), advice?.toJson());
        if (advice != null) compared++;
      }
      expect(compared, greaterThan(3));
    });

    test('guesses only cards that the opponent can have, one for each', () {
      final (states, _) = play(4);
      for (final state in states.where((state) => !state.isGameOver)) {
        final seat = state.waitsFor!;
        final guessed = withGuessedDeck(state, seat, catalog);
        final (before, after) = (
          state.boardOf(seat.opponent),
          guessed.boardOf(seat.opponent),
        );
        final leader = catalog.require(before.leader.cardId);
        for (final (own, other) in [
          (before.hand, after.hand),
          (before.deck, after.deck),
          (before.life, after.life),
        ]) {
          expect(
            other.map((card) => card.instanceId),
            own.map((card) => card.instanceId),
          );
          for (final card in other) {
            final CardDefinition(:type) = catalog.require(card.cardId);
            expect(type, isNot(CardType.leader));
            expect(
              catalog.allowsColors(catalog.require(card.cardId), leader),
              isTrue,
            );
          }
        }
        expect(guessed.boardOf(seat), same(state.boardOf(seat)));
        expect(after.trash, same(before.trash));
      }
    });

    test('keeps what a choice has shown, and what lies face up', () {
      final (states, _) = play(4);
      final state = states[12];
      final board = state.p2;
      final shown = board.deck.first;
      final up = CardInstance(
        instanceId: board.life.first.instanceId,
        cardId: board.life.first.cardId,
        faceUp: true,
      );
      final guessed = withGuessedDeck(
        state
            .withBoard(.p2, board.copyWith(life: [up, ...board.life.skip(1)]))
            .copyWith(
              pendingPrompt: SelectFromRevealedPrompt(
                player: .p1,
                sourceInstanceId: board.leader.instanceId,
                revealedCards: [shown],
                eligibleInstanceIds: [shown.instanceId],
              ),
            ),
        .p1,
        catalog,
      );
      expect(guessed.p2.deck.first, same(shown));
      expect(guessed.p2.life.first, same(up));
    });
  });

  test('has an idea for each decision, and only ones that the rules allow', () {
    final coach = MatchCoach(catalog);
    final (states, _) = play(4);
    final kinds = <Type>{};
    for (final state in states.where((state) => !state.isGameOver)) {
      final seat = state.waitsFor!;
      final legal = engine.legalActions(state, seat);
      final advice = coach.advise(state, seat);
      if (legal.where((action) => action is! ConcedeAction).length < 2) {
        expect(advice, isNull);
        continue;
      }
      expect(advice!.ideas, hasLength(inInclusiveRange(1, 3)));
      for (final CoachIdea(:action, :move, :chance) in advice.ideas) {
        expect(engine.applyAction(state, seat, action).valueOrNull, isNotNull);
        expect(move, isNotEmpty);
        expect(
          chance,
          action is ChooseTurnOrderAction ? isNull : inInclusiveRange(0, 1),
        );
        kinds.add(action.runtimeType);
      }
      expect(coach.advise(state, seat.opponent), isNull);
      expect(CoachAdvice.fromJson(advice.toJson()).ideas, advice.ideas);
    }
    expect(
      kinds,
      containsAll([ChooseTurnOrderAction, MulliganAction, DeclareAttackAction]),
    );
  });

  test('gives the same advice whatever the hidden cards are', () {
    final (states, _) = play(7);
    // The same cards in other places: nobody at the table could tell.
    PlayerBoardState mixed(PlayerBoardState board, {required bool hideHand}) {
      final places = [if (hideHand) board.hand, board.deck, board.life];
      final ids = [
        for (final place in places)
          for (final card in place) card.cardId,
      ].reversed.iterator;
      List<CardInstance> filled(List<CardInstance> place) => [
        for (final card in place)
          CardInstance(
            instanceId: card.instanceId,
            cardId: (ids..moveNext()).current,
          ),
      ];
      return board.copyWith(
        hand: hideHand ? filled(board.hand) : board.hand,
        deck: filled(board.deck),
        life: filled(board.life),
      );
    }

    var compared = 0;
    for (final state in states.where(
      (state) =>
          !state.isGameOver &&
          state.waitsFor == .p1 &&
          state.pendingPrompt == null,
    )) {
      final other = state.copyWith(
        p1: mixed(state.p1, hideHand: false),
        p2: mixed(state.p2, hideHand: true),
      );
      expect(
        MatchCoach(catalog).advise(other, .p1)?.toJson(),
        MatchCoach(catalog).advise(state, .p1)?.toJson(),
      );
      compared++;
    }
    expect(compared, greaterThan(5));
  });

  test('sees how to win in this turn', () {
    final bot = PlanningBot(catalog);
    for (var seed = 1; seed < 40; seed++) {
      for (final state in play(seed).$1) {
        final chance = state.waitsFor == .p1 ? bot.winNowOf(state, .p1) : null;
        if (chance == null || chance < 0.9) continue;
        final advice = MatchCoach(catalog).advise(state, .p1)!;
        expect(advice.winNow, closeTo(chance, 0.01));
        expect(advice.best.chance, greaterThanOrEqualTo(advice.winNow!));
        expect(
          advice.best.action,
          anyOf(isA<DeclareAttackAction>(), isA<AttachEnergyAction>()),
        );
        return;
      }
    }
    fail('No match had such a turn.');
  });

  test('advises no attack that cannot hit', () {
    final policy = SoloBot(catalog);
    // This bot may do everything, and has learned nothing.
    final free = CardCatalog.fromManifest(
      CardPackManifest.fromJson({
        ...catalog.manifest.toJson(),
        'bot': PlanningWeights(
          network: BotNetwork.untrained(const [], seed: 3),
          isFree: true,
        ).toJson(),
      }),
    );
    expect(free.manifest.bot!.isFree, isTrue);
    final coach = MatchCoach(free);
    final bot = PlanningBot(free, weights: free.manifest.bot!);
    var useless = 0;
    for (final state in play(9).$1) {
      final seat = state.waitsFor;
      if (seat == null) continue;
      final advice = coach.advise(state, seat);
      if (advice == null || state.pendingPrompt != null) continue;
      final liked = bot.decide(state, seat).action;
      if (policy.withoutVoid([liked], state, seat).isEmpty) useless++;
      final moves = [for (final idea in advice.ideas) idea.action];
      expect(policy.withoutVoid(moves, state, seat), moves);
    }
    expect(useless, isPositive);
  });

  test('goes on with a match, and notices another one', () {
    final (states, record) = play(4);
    final coach = MatchCoach(catalog);
    Object? fresh(ReplayRecord record, PlayerSeat seat) =>
        MatchCoach(catalog).adviseIn(record, seat)?.toJson();
    final steps = [
      for (var i = 0; i < states.length - 1; i++)
        if (states[i].waitsFor == .p1) i,
    ];
    // Forward, and back as in a new try from an earlier moment.
    for (final step in [steps[3], steps[9], steps[5]]) {
      final part = upTo(record, step);
      expect(coach.adviseIn(part, .p1)?.toJson(), fresh(part, .p1));
    }
    // As long as the last one, but another match.
    final other = upTo(play(5).$2, steps[5]);
    final seat = replayToStep(catalog, other, steps[5]).valueOrNull!.waitsFor!;
    expect(coach.adviseIn(other, seat)?.toJson(), fresh(other, seat));
  });

  test('plays only what is new, also from a copy of the record', () {
    final (_, record) = play(4);
    final coach = MatchCoach(catalog);
    for (final step in [20, 30, 30]) {
      final copy = ReplayRecord.fromJson(upTo(record, step).toJson());
      coach.adviseIn(copy, .p1);
      expect(coach.replayed, step);
    }
  });

  test('advises no Counter and no Energy that is wasted', () {
    final policy = SoloBot(catalog);
    final free = CardCatalog.fromManifest(
      CardPackManifest.fromJson({
        ...catalog.manifest.toJson(),
        'bot': PlanningWeights(
          network: BotNetwork.untrained(const [], seed: 3),
          isFree: true,
        ).toJson(),
      }),
    );
    final coach = MatchCoach(free);
    final bot = PlanningBot(free, weights: free.manifest.bot!);
    var (counters, energy) = (0, 0);
    for (final seed in [9, 10, 11]) {
      for (final state in play(seed).$1) {
        final seat = state.waitsFor;
        if (seat == null || state.pendingPrompt != null) continue;
        final advice = coach.advise(state, seat);
        if (advice == null) continue;
        final liked = bot.decide(state, seat).action;
        bool isWaste(GameAction action) => switch (action) {
          PlayCounterCardAction(:final handInstanceId) =>
            !policy
                .withoutWaste(engine.legalActions(state, seat), state, seat)
                .whereType<PlayCounterCardAction>()
                .any((other) => other.handInstanceId == handInstanceId),
          AttachEnergyAction() =>
            policy.withoutWaste([action], state, seat).isEmpty,
          _ => false,
        };
        if (isWaste(liked)) {
          liked is AttachEnergyAction ? energy++ : counters++;
        }
        expect(advice.ideas.map((idea) => idea.action).where(isWaste), isEmpty);
      }
    }
    expect(counters, isPositive);
    expect(energy, isPositive);
  });

  test('thinks no more once it is closed', () {
    final coach = LocalCoach(catalog);
    final answer = coach.advise(upTo(play(4).$2, 5), .p1);
    coach.close();
    expect(answer, throwsStateError);
  });

  test('says so when the match cannot be played again', () {
    final record = ReplayRecord(
      matchId: 'm',
      packVersion: '1',
      seed: 1,
      p1Deck: red,
      p2Deck: blue,
      actions: const [
        ReplayActionEntry(
          seq: 1,
          actor: .p1,
          action: DeclareAttackAction(
            attackerInstanceId: 'nobody',
            targetInstanceId: 'nothing',
          ),
        ),
      ],
    );
    expect(LocalCoach(catalog).advise(record, .p1), throwsStateError);
  });

  test('knows the cards that an idea is about', () {
    Set<String> of(GameAction action) =>
        CoachIdea(action: action, move: '').cards;
    expect(
      of(
        const DeclareAttackAction(
          attackerInstanceId: 'a',
          targetInstanceId: 'b',
        ),
      ),
      {'a', 'b'},
    );
    expect(of(const PlayCardAction(handInstanceId: 'h')), {'h'});
    expect(of(const DeclareBlockerAction()), isEmpty);
    expect(of(const EndMainPhaseAction()), isEmpty);
  });
}
