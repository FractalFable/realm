import 'deck.dart';
import 'game_engine.dart';
import 'game_state.dart';
import 'projector.dart';

/// Plays along with a match that goes on elsewhere, for a coach or a bot on
/// another thread.
class FollowedMatch {
  /// Plays with the engine.
  FollowedMatch(this._engine);

  final GameEngine _engine;
  (ReplayRecord, GameState)? _last;

  /// How many actions [after] has played so far. If a record goes on from the
  /// one before, these are only the new ones.
  int replayed = 0;

  /// The match after all actions of [record]. Fails if they do not fit.
  GameState after(ReplayRecord record) {
    final (state, done) = switch (_last) {
      (final last, final state) when _goesOnFrom(last, record) => (
        state,
        last.actions.length,
      ),
      _ => (
        _engine
            .createMatch(
              matchId: record.matchId,
              p1Deck: record.p1Deck,
              p2Deck: record.p2Deck,
              seed: record.seed,
              terms: record.terms,
            )
            .valueOrNull,
        0,
      ),
    };
    var now = state;
    for (final ReplayActionEntry(:actor, :action) in record.actions.skip(
      done,
    )) {
      replayed++;
      now = now == null
          ? null
          : _engine.replayAction(now, actor, action).valueOrNull;
    }
    if (now == null) throw StateError('The match cannot be played again.');
    _last = (record, now);
    return now;
  }

  static bool _goesOnFrom(ReplayRecord last, ReplayRecord record) =>
      last.matchId == record.matchId &&
      last.seed == record.seed &&
      last.terms == record.terms &&
      _isSameDeck(last.p1Deck, record.p1Deck) &&
      _isSameDeck(last.p2Deck, record.p2Deck) &&
      last.actions.length <= record.actions.length &&
      last.actions.indexed.every(
        (entry) =>
            entry.$2.actor == record.actions[entry.$1].actor &&
            isSameAction(entry.$2.action, record.actions[entry.$1].action),
      );

  /// Another thread gets a copy of the record with each question.
  static bool _isSameDeck(DeckList a, DeckList b) =>
      identical(a, b) || a.toJson().toString() == b.toJson().toString();
}

/// Whether [a] and [b] do the same, also if one is a copy.
bool isSameAction(GameAction a, GameAction b) =>
    identical(a, b) || a.toJson().toString() == b.toJson().toString();
