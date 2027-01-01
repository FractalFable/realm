import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final engine = GameEngine(catalog);

  /// A match in which the bot plays for both, until [other] does something else
  /// for Player 1 once. Also gives the step at which it did.
  (ReplayRecord, int?) play({
    required int seed,
    GameAction? Function(GameState state, List<GameAction> legal)? other,
    BotDifficulty first = .standard,
    int most = 1000,
  }) {
    final (p1, p2) = (buildStarterDeck(.red), buildEx02StarterDeck());
    var state = engine
        .createMatch(matchId: 'm', p1Deck: p1, p2Deck: p2, seed: seed)
        .valueOrNull!;
    final bots = {
      PlayerSeat.p1: SoloBot(catalog, difficulty: first),
      PlayerSeat.p2: SoloBot(catalog, difficulty: .novice),
    };
    final actions = <ReplayActionEntry>[];
    int? otherStep;
    while (!state.isGameOver && actions.length < most) {
      final seat = engine.legalActions(state, .p1).isNotEmpty
          ? PlayerSeat.p1
          : PlayerSeat.p2;
      var action = bots[seat]!.chooseAction(state, seat);
      if (seat == .p1 && otherStep == null) {
        if (other?.call(state, engine.legalActions(state, seat))
            case final changed?) {
          action = changed;
          otherStep = actions.length;
        }
      }
      state = engine.applyAction(state, seat, action).valueOrNull!;
      actions.add(
        ReplayActionEntry(seq: state.sequence, actor: seat, action: action),
      );
    }
    return (
      ReplayRecord(
        matchId: 'm',
        packVersion: '1',
        seed: seed,
        p1Deck: p1,
        p2Deck: p2,
        actions: actions,
      ),
      otherStep,
    );
  }

  test('reviews each decision of one player, the same way every time', () {
    final (record, _) = play(seed: 4, most: 60);
    final reviewer = MatchReviewer(catalog, record, .p1);
    expect(reviewer.decisions, isNotEmpty);
    for (final step in reviewer.decisions) {
      expect(record.actions[step].actor, PlayerSeat.p1);
      expect(record.actions[step].action, isNot(isA<ChooseTurnOrderAction>()));
    }
    final step = reviewer.decisions.last;
    final move = reviewer.review(step);
    expect(move.step, step);
    expect(move.chance, inInclusiveRange(0, 1));
    expect(MatchReviewer(catalog, record, .p1).review(step), move);
    expect(ReviewedMove.fromJson(move.toJson()), move);
  });

  test('sees that a player gave up a win', () {
    final bot = PlanningBot(catalog);
    (ReplayRecord, int)? found;
    for (var seed = 1; seed < 30 && found == null; seed++) {
      final (record, step) = play(
        seed: seed,
        other: (state, _) => (bot.winNowOf(state, .p1) ?? 0) > 0.9
            ? const EndMainPhaseAction()
            : null,
      );
      if (step != null) {
        found = (record, step);
      }
    }
    final (record, step) = found!;
    final move = MatchReviewer(catalog, record, .p1).review(step);
    expect(move.played, 'end the phase');
    expect(move.kind, MoveKind.endTurn);
    expect(move.betterKind, isNot(MoveKind.endTurn));
    expect(ReviewedMove.fromJson(move.toJson()), move);
    expect(move.winMissed, greaterThan(0.9));
    expect(move.betterChance, greaterThan(0.9));
    expect(move.loss, greaterThan(0.04));
    // For a player, so without the instances of cards.
    expect(move.better, isNot(contains('[')));
  });

  test('claims no missed win when the match breaks off', () {
    final bot = PlanningBot(catalog);
    for (var seed = 1; seed < 30; seed++) {
      final (record, step) = play(
        seed: seed,
        other: (state, legal) => (bot.winNowOf(state, .p1) ?? 0) < 0.9
            ? null
            : legal
                  .whereType<DeclareAttackAction>()
                  .where(
                    (attack) =>
                        attack.targetInstanceId != state.p2.leader.instanceId,
                  )
                  .firstOrNull,
      );
      if (step == null) continue;
      final cut = ReplayRecord(
        matchId: record.matchId,
        packVersion: record.packVersion,
        seed: record.seed,
        p1Deck: record.p1Deck,
        p2Deck: record.p2Deck,
        actions: record.actions.take(step + 1).toList(),
      );
      final reviewer = MatchReviewer(catalog, cut, .p1);
      expect(reviewer.review(step).winMissed, isNull);
      return;
    }
    fail('No match had such an attack.');
  });

  test('blames no move for a win that the next one still has', () {
    // The player gets ready and then wins in this turn. Played on quickly, each
    // of these moves seemed to give a third of the chance away.
    final (record, _) = play(seed: 339);
    final reviewer = MatchReviewer(catalog, record, .p1);
    final turn = reviewer.decisions.where((step) => step >= 75 && step <= 81);
    expect(turn.length, greaterThan(4));
    for (final step in turn) {
      expect(reviewer.review(step).better, isNull, reason: '$step');
      final move = reviewer.review(step, isCareful: true);
      expect(move.better, isNull, reason: '$step: ${move.played}');
      expect(move.chance, greaterThan(0.9), reason: '$step: ${move.played}');
    }
  });

  test('tells a block and a counter from letting an attack through', () {
    for (final (action, kind) in <(GameAction, MoveKind)>[
      (const DeclareBlockerAction(), .letThrough),
      (const DeclareBlockerAction(blockerInstanceId: 'a'), .block),
      (const PassCounterStepAction(), .letThrough),
      (const PlayCounterCardAction(handInstanceId: 'a'), .counter),
      (const MulliganAction(keepHand: true), .hand),
      (const ResolveLifeTriggerAction(activateTrigger: true), .choice),
    ]) {
      expect(MoveKind.of(action), kind);
    }
  });

  test('names no card that the player does not see', () {
    // The cards are there once somebody has chosen who goes first.
    final (record, _) = play(seed: 1, most: 1);
    final state = replayToStep(catalog, record, 1).valueOrNull!;
    String told(String id, PlayerSeat? seat) => moveInWords(
      catalog,
      state,
      SelectTargetsAction(targetInstanceIds: [id]),
      seenBy: seat,
    );
    final (hand, deck) = (state.p1.hand.first, state.p1.deck.first);
    final name = catalog.require(hand.cardId).nameWithId;
    expect(told(hand.instanceId, .p1), 'choose $name');
    expect(told(hand.instanceId, .p2), 'choose a card');
    expect(told(deck.instanceId, .p1), 'choose a card');
    expect(told(deck.instanceId, null), contains('[${deck.instanceId}]'));
  });

  test('tells somebody who gave up too early', () {
    final (record, step) = play(
      seed: 2,
      other: (state, legal) => state.turnNumber >= 3 && legal.length > 3
          ? const ConcedeAction()
          : null,
    );
    final move = MatchReviewer(catalog, record, .p1).review(step!);
    expect(move.played, 'give up');
    expect(move.chance, 0);
    expect(move.better, isNotNull);
    expect(move.betterChance, greaterThanOrEqualTo(0.25));
  });

  test('finds next to nothing in the play of the bot itself', () {
    final (record, _) = play(seed: 9, first: .planning, most: 80);
    final reviewer = MatchReviewer(catalog, record, .p1);
    final moves = [
      for (final step in reviewer.decisions) reviewer.review(step),
    ];
    expect(moves.length, greaterThan(10));
    expect(
      moves.where((move) => move.better != null).length,
      lessThanOrEqualTo(moves.length ~/ 10),
    );
  });

  test('stops at an action that is refused today', () {
    final (record, _) = play(seed: 4, most: 60);
    final broken = ReplayRecord(
      matchId: record.matchId,
      packVersion: record.packVersion,
      seed: record.seed,
      p1Deck: record.p1Deck,
      p2Deck: record.p2Deck,
      actions: [
        ...record.actions.take(30),
        const ReplayActionEntry(
          seq: 0,
          actor: .p1,
          action: PlayCardAction(handInstanceId: 'gone'),
        ),
        ...record.actions.skip(30),
      ],
    );
    final decisions = MatchReviewer(catalog, broken, .p1).decisions;
    expect(decisions, isNotEmpty);
    expect(decisions.last, lessThan(30));
  });
}
