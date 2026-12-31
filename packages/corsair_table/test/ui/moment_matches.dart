import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/moment_events.dart';
import 'package:corsair_table/src/ui/table_effects.dart';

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
