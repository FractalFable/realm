import 'card_catalog.dart';
import 'game_engine.dart';
import 'game_state.dart';
import 'match_rules.dart';
import 'planning_bot.dart';

/// What a [PlanningBot] likes, next to winning.
///
/// A style is a matter of taste, so it only decides between moves that are
/// nearly as good as the best one. It never says how good a move is: that is up
/// to the bot's [PlanningWeights], which know nothing of styles and never learn
/// from a bot that has one. So a better bot is also better with each style.
enum BotStyle {
  /// Always the move that wins most often.
  balanced,

  /// Goes for the opponent's Life, and makes them spend their hand on it.
  aggressive,

  /// Keeps its own Life and cards, and clears the opponent's Characters.
  careful;

  /// Parses a [BotStyle] case-insensitively from [name].
  static BotStyle fromName(String name) {
    final normalized = name.trim().toLowerCase();
    for (final value in values) {
      if (value.name == normalized) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'style', 'Unknown BotStyle.');
  }

  /// How much this style likes that [seat] makes [move] in [state], from -1 to
  /// 1, or `null` if that is no matter of style. That goes for choices for an
  /// effect, because what is bold there depends on the card, and for what
  /// prepares attacks: a style must not attack before that is done.
  double? likes(
    GameState state,
    PlayerSeat seat,
    GameAction move,
    CardCatalog catalog,
  ) => switch ((this, move)) {
    (.balanced, _) => null,
    (.aggressive, DeclareAttackAction(:final targetInstanceId)) =>
      _isLeader(state, seat, targetInstanceId) ? 1 : -1,
    // It takes a hit rather than lose an attacker or a card for it.
    (.aggressive, DeclareBlockerAction(blockerInstanceId: _?)) => -1,
    (.aggressive, PlayCounterCardAction()) => -.5,
    (.aggressive, EndMainPhaseAction()) => -1,
    (
      .careful,
      DeclareAttackAction(:final attackerInstanceId, :final targetInstanceId),
    ) =>
      // A rested Blocker can't defend.
      _canBlock(state, attackerInstanceId, catalog)
          ? -1
          : _isLeader(state, seat, targetInstanceId)
          ? 0
          : 1,
    (.careful, DeclareBlockerAction(blockerInstanceId: _?)) => 1,
    (.careful, PlayCounterCardAction()) => .5,
    (_, DeclareBlockerAction() || PassCounterStepAction()) => 0,
    (_, EndMainPhaseAction()) => 0,
    _ => null,
  };

  static bool _isLeader(GameState state, PlayerSeat seat, String id) =>
      state.boardOf(seat.opponent).leader.instanceId == id;

  static bool _canBlock(GameState state, String id, CardCatalog catalog) =>
      switch (state.findInPlay(id)) {
        (_, final card) => state.canBlock(card, catalog),
        null => false,
      };

  /// The one of [moves], the best first, that this style takes. `worth` is how
  /// good it is, see [PlannedMove.scores], `chance` how likely it wins, and
  /// `liked` what [likes] says.
  /// [hasHunches] is whether a network has a part in it.
  int choose(
    List<({double worth, double chance, double? liked})> moves, {
    required bool hasHunches,
  }) {
    final scale = hasHunches ? 1 : _withoutHunches;
    final taste = _taste * scale;
    final (worth: top, chance: topChance, :liked) = moves.first;
    if (liked == null) {
      return 0;
    }
    var best = 0;
    var most = top + taste * liked;
    for (final (i, (:worth, :chance, :liked)) in moves.indexed) {
      if (liked != null &&
          worth >= top - _patience * scale &&
          chance >= topChance - _risk &&
          worth + taste * liked > most) {
        best = i;
        most = worth + taste * liked;
      }
    }
    return best;
  }

  /// How much worse than the best a move may be, and what it is worth to a
  /// style that it likes a move. Both are on the scale that
  /// [PlannedMove.scores] had when a chance to win counted 25 in them, which
  /// is what [choose] gets.
  ///
  /// Both come from matches against the same bot without a style. With 10 and 8,
  /// a style lost clearly more often, and with 3 and 3, it was hard to tell from
  /// the others.
  static const double _patience = 6;
  static const double _taste = 5;

  /// How much of its chance to win a style gives up at most for one move. A
  /// hunch of the network can hide such a loss in the scores.
  static const double _risk = .1;

  /// The share of both for a bot without a network, whose scores are closer
  /// together because they lack its hunches.
  static const double _withoutHunches = 1 / 3;
}
