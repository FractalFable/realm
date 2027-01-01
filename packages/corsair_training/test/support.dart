import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_training/corsair_training.dart';

final catalog = buildDefaultCorsairCatalog();
final leaders = [
  for (final card in catalog.byId.values)
    if (card.type == .leader) card.id,
];

/// How a match against the Leader at [opponent] ended.
PlayedResult result(String id, {bool won = false, int opponent = 1}) =>
    PlayedResult(
      id: id,
      mode: PlayedResult.soloMode,
      startedAt: DateTime(2027, 1, 2).millisecondsSinceEpoch,
      deckName: 'Red Rush',
      leaderId: leaders.first,
      opponentLeaderId: leaders[opponent],
      wentFirst: true,
      won: won,
    );

/// A decision that gave [loss] away.
ReviewedMove move(
  int step, {
  double loss = 0.2,
  MoveKind kind = .play,
  MoveKind betterKind = .play,
  double? winMissed,
}) => ReviewedMove(
  step: step,
  turn: step ~/ 5 + 1,
  played: 'play Deckhand (EX01-003)',
  kind: kind,
  chance: 0.3,
  better: loss == 0 ? null : 'attack Example with Deckhand (EX01-003)',
  betterKind: loss == 0 ? null : betterKind,
  betterChance: loss == 0 ? null : 0.3 + loss,
  winMissed: winMissed,
);

MatchFindings findings(
  List<ReviewedMove> moves, {
  Set<int> solved = const {},
}) => MatchFindings(decisions: 20, moves: moves, solved: solved);

/// A short match that the player at `p1` gave up.
final MatchRecord playedMatch = _play();

MatchRecord _play() {
  final engine = GameEngine(catalog);
  final (p1, p2) = (buildStarterDeck(.red), buildStarterDeck(.blue));
  var state = engine
      .createMatch(matchId: 'm', p1Deck: p1, p2Deck: p2, seed: 5)
      .valueOrNull!;
  final bot = SoloBot(catalog);
  final actions = <ReplayActionEntry>[];
  void act(PlayerSeat seat, GameAction action) {
    state = engine.applyAction(state, seat, action).valueOrNull!;
    actions.add(
      ReplayActionEntry(seq: state.sequence, actor: seat, action: action),
    );
  }

  while (actions.length < 30) {
    final seat = engine.legalActions(state, .p1).isNotEmpty
        ? PlayerSeat.p1
        : PlayerSeat.p2;
    act(seat, bot.chooseAction(state, seat));
  }
  act(.p1, const ConcedeAction());
  final record = ReplayRecord(
    matchId: 'm',
    packVersion: '1',
    seed: 5,
    p1Deck: p1,
    p2Deck: p2,
    actions: actions,
  );
  return MatchRecord(
    id: 'm',
    mode: PlayedResult.soloMode,
    p1Handle: 'You',
    p2Handle: 'Bot',
    startedAt: 0,
    cards: cardsChecksum(catalog, [p1, p2]),
    record: record,
    steps: MatchRecorder.replay(catalog, record)!.steps,
    result: MatchResult.of(state),
  );
}

/// Matches in memory.
class FakeMatches(
  final Map<String, MatchRecord> logs, [
  final List<PlayedResult> others = const [],
]) implements PlayedMatches {
  @override
  List<PlayedResult> results() => [
    ...others,
    for (final id in logs.keys)
      if (!others.any((other) => other.id == id)) result(id),
  ];

  @override
  List<String> get ids => logs.keys.toList();

  @override
  MatchRecord? load(String id) => logs[id];
}

/// Answers when the test says so.
class FakeReviewer {
  final List<({ReplayRecord record, List<int>? steps})> asked = [];
  final List<Completer<List<ReviewedMove>>> answers = [];
  int opened = 0;
  int closed = 0;

  MoveReviewer open(CardCatalog _) {
    opened++;
    return (
      review: (record, seat, {steps}) {
        asked.add((record: record, steps: steps));
        answers.add(.new());
        return answers.last.future;
      },
      close: () => closed++,
    );
  }
}
