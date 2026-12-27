import 'package:corsair_core/corsair_core.dart';

import '../repositories/match_log_store.dart';

/// Writes the private log of the solo or goldfish match that is played, and
/// keeps it on the device after each action.
class MatchLogger {
  /// Starts the log of a match that has come to `state` with [record].
  /// If something was played already, this goes on with the log that was kept.
  MatchLogger(
    this._catalog,
    this._store, {
    required this._state,
    required ReplayRecord record,
    required this.mode,
    required this.difficulty,
    required this.p1Handle,
    required this.p2Handle,
    int Function()? now,
  }) : _now = now ?? _clock {
    final kept = _keptLog(record);
    _startedAt = kept?.startedAt ?? _now();
    _id = kept?.id ?? '$_startedAt-${record.matchId}';
    _note = kept?.note;
    _table = kept?.table;
    _recorder = kept != null
        ? .resume(_catalog, kept, _state)
        // The log is gone, but not the match.
        : MatchRecorder.replay(_catalog, record) ??
              MatchRecorder(_catalog, _state);
    // Those that the match began with.
    _cards =
        kept?.cards ?? cardsChecksum(_catalog, [record.p1Deck, record.p2Deck]);
  }

  static int _clock() => DateTime.now().millisecondsSinceEpoch;

  final CardCatalog _catalog;
  final MatchLogStore? _store;
  final int Function() _now;
  GameState _state;

  /// See [MatchRecord.mode].
  final String mode;

  /// See [MatchRecord.difficulty].
  final String? difficulty;

  /// What the player is called.
  final String p1Handle;

  /// What the opponent is called.
  final String p2Handle;

  late final MatchRecorder _recorder;
  late final String _id;
  late final int _startedAt;
  late final String _cards;
  String? _note;
  Map<String, Object?>? _table;

  MatchRecord? _keptLog(ReplayRecord record) {
    final store = _store;
    if (store == null || record.actions.isEmpty) {
      return null;
    }
    for (final id in store.ids.reversed) {
      final log = id.endsWith('-${record.matchId}') ? store.load(id) : null;
      if (log != null &&
          log.record.seed == record.seed &&
          log.record.actions.length == record.actions.length) {
        return log;
      }
    }
    return null;
  }

  /// An action has led to [state].
  void acted(GameState state) {
    _recorder.acted(state, _now() - _startedAt);
    _state = state;
  }

  /// [action] was refused or failed.
  void failed(MatchProblemKind kind, String text, {GameAction? action}) =>
      _recorder.failed(kind, text, action: action);

  /// Adds what the player wrote, with the table as it is now.
  void addNote(String text) {
    _note = [?_note, text].join('\n\n');
    try {
      _table = describeTable(_catalog, _state);
      // The report matters most when the match is broken.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      _table = {'error': '$error'};
    }
  }

  /// The log after the actions of [record].
  MatchRecord logOf(ReplayRecord record) => MatchRecord(
    id: _id,
    mode: mode,
    difficulty: difficulty,
    p1Handle: p1Handle,
    p2Handle: p2Handle,
    startedAt: _startedAt,
    cards: _cards,
    record: record,
    steps: _recorder.steps,
    problems: _recorder.problems,
    result: .of(_state),
    note: _note,
    table: _table,
  );

  /// Keeps the log on the device, unless nothing has been played yet.
  void save(ReplayRecord record) {
    if (record.actions.isNotEmpty || _recorder.problems.isNotEmpty) {
      _store?.save(logOf(record));
    }
  }
}
