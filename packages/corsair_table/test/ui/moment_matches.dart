import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/src/table_changes.dart';
import 'package:corsair_table/src/ui/moment_events.dart';

final momentCatalog = buildStarterCatalog();
final _engine = GameEngine(momentCatalog);
final _bot = SoloBot(momentCatalog);

/// All states of a match between two bots.
List<GameState> _match(int number) {
  var state = _engine
      .createMatch(
        matchId: 'm$number',
        p1Deck: buildStarterDeck(CardColor.values[number % 6]),
        p2Deck: buildStarterDeck(CardColor.values[(number + 1) % 6]),
        seed: number,
      )
      .valueOrNull!;
  final states = [state];
  for (var step = 0; step < 400 && !state.isGameOver; step++) {
    final actor =
        state.pendingPrompt?.player ??
        state.battle?.defenderSeat ??
        state.activePlayer;
    states.add(
      state = _engine
          .applyAction(state, actor, _bot.chooseAction(state, actor))
          .valueOrNull!,
    );
  }
  return states;
}

final List<List<GameState>> momentMatches = [
  for (var i = 0; i < 6; i++) _match(i),
];

/// What cards do between two states.
List<TableMoment> momentsIn(
  ProjectedGameState before,
  ProjectedGameState after, {
  MomentStyle Function(CardMoment)? styleOf,
}) => momentsBetween(
  before,
  after,
  effects: tableEffectsBetween(before, after),
  catalog: momentCatalog,
  styleOf: styleOf ?? (_) => .slam,
);

/// [after] as if the Character that [before] still has had an effect for its
/// own knockout, which the built-in cards do not have.
GameState withEffectOfKnockedOut(GameState before, GameState after) {
  final out = after.log
      .skipWhile((entry) => entry.sequence <= before.sequence)
      .firstWhere((entry) => entry.type == 'characterKo')
      .targetInstanceIds
      .first;
  final sequence = after.sequence + 1;
  return after.copyWith(
    sequence: sequence,
    log: [
      ...after.log,
      GameLogEntry(
        sequence: sequence,
        turnNumber: after.turnNumber,
        actor: before.p1.characters.any((card) => card.instanceId == out)
            ? .p1
            : .p2,
        type: 'abilityTriggered',
        message: 'P1 used an effect.',
        sourceInstanceId: out,
      ),
    ],
  );
}
