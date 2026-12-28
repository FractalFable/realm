import 'package:corsair_core/corsair_core.dart';

import '../repositories/match_log_store.dart';

/// Writes the private log of the solo or goldfish match that is played, and
/// keeps it on the device after each action.
class MatchLogger {
  /// Starts the log of a match that has come to `state` with [record].
  /// If it `resumes` a match, this goes on with the log that was kept.
  MatchLogger(
    this._catalog,
    this._store, {
    required this._state,
    required ReplayRecord record,
    required this.mode,
    required this.difficulty,
    required this.style,
    required this.p1Handle,
    required this.p2Handle,
    bool resumes = false,
    String? appVersion,
    int Function()? now,
  }) : _now = now ?? _clock {
    final kept = resumes ? _keptLog(record) : null;
    _startedAt = kept?.startedAt ?? _now();
    _id = kept?.id ?? '$_startedAt-${record.matchId}';
    _note = kept?.note;
    _table = kept?.table;
    _recorder = kept != null
        ? .resume(_catalog, kept, _state)
        // The log is gone, but not the match.
        : MatchRecorder.replay(_catalog, record) ??
              MatchRecorder(_catalog, _state);
    final versions = MatchVersions.of(
      _catalog,
      app: appVersion,
      step: record.actions.length,
    );
    _versions = [
      ...?kept?.versions,
      // Without its log, nobody knows what a match began with.
      if (!(kept?.versions.lastOrNull?.isSameAs(versions) ?? false)) versions,
    ];
    _marks = [...?kept?.marks];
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

  /// See [MatchRecord.style].
  final String? style;

  /// What the player is called.
  final String p1Handle;

  /// What the opponent is called.
  final String p2Handle;

  late final MatchRecorder _recorder;
  late final String _id;
  late final int _startedAt;
  late final String _cards;
  late final List<MatchVersions> _versions;
  late final List<MatchMark> _marks;
  String? _note;
  Map<String, Object?>? _table;

  MatchRecord? _keptLog(ReplayRecord record) {
    final store = _store;
    if (store == null) {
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

  /// See [MatchRecord.marks].
  List<MatchMark> get marks => List.unmodifiable(_marks);

  /// An action has led to [state]. [bot] says why, if the bot compared moves.
  void acted(GameState state, {BotThoughts? bot}) {
    _recorder.acted(state, _now() - _startedAt, bot: bot);
    _state = state;
  }

  /// [action] was refused or failed.
  void failed(MatchProblemKind kind, String text, {GameAction? action}) =>
      _recorder.failed(kind, text, action: action);

  /// Adds what the player wrote, with the table as it is now.
  void addNote(String text) {
    _note = [?_note, text].join('\n\n');
    _table = _describe(_state);
  }

  Map<String, Object?> _describe(GameState state) {
    try {
      return describeTable(_catalog, state);
      // The report matters most when the match is broken.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      return {'error': '$error'};
    }
  }

  /// The most marks of a match. Each has the whole table with it.
  static const maxMarks = 20;

  /// Marks [state], which the player sees after [step] actions. Returns `false`
  /// if there is no room for more marks. A moment is only marked once.
  bool mark(GameState state, int step) {
    if (_marks.any((mark) => mark.step == step)) {
      return true;
    }
    if (_marks.length >= maxMarks) {
      return false;
    }
    _marks.add(
      MatchMark(step: step, at: _now() - _startedAt, table: _describe(state)),
    );
    return true;
  }

  /// The log after the actions of [record].
  MatchRecord logOf(ReplayRecord record) => MatchRecord(
    id: _id,
    mode: mode,
    difficulty: difficulty,
    style: style,
    p1Handle: p1Handle,
    p2Handle: p2Handle,
    startedAt: _startedAt,
    cards: _cards,
    record: record,
    steps: _recorder.steps,
    problems: _recorder.problems,
    versions: _versions,
    marks: marks,
    result: .of(_state),
    note: _note,
    table: _table,
  );

  /// Keeps the log on the device, unless nothing has been played yet.
  void save(ReplayRecord record) {
    if (record.actions.isNotEmpty ||
        _recorder.problems.isNotEmpty ||
        _marks.isNotEmpty) {
      _store?.save(logOf(record));
    }
  }
}
