import 'dart:convert';
import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_sync/corsair_sync.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/foundation.dart';
import 'package:realm_client/realm_client.dart';

import 'mode_match.dart';

typedef _Json = Map<String, Object?>;

/// Something that goes on until it is over, such as a voyage with its unfinished
/// fight, or only an unfinished match.
@immutable
class const KeptRun._({
  /// The same for two devices that are at different places of one run.
  required final String id,

  /// What the player calls it, such as "a voyage in sea 2, with 3 wins".
  required final String label,

  /// The Leader of its deck, or `null` if the [label] says enough.
  required final String? leaderId,
  required final bool isOver,

  /// How far it is. The first number that differs counts.
  required final List<int> _progress,
  required final _Json? _run,
  required final SavedLocalMatch? _match,
}) {
  /// Whether this one is further than [other].
  bool isAhead(KeptRun other) {
    for (var i = 0; i < min(_progress.length, other._progress.length); i++) {
      if (_progress[i] != other._progress[i]) {
        return _progress[i] > other._progress[i];
      }
    }
    return false;
  }

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {'run': ?_run, 'match': ?_match?.toJson()};
}

/// What is known of a run from its JSON. Throws if it is something else.
typedef _About = ({
  String id,
  String label,
  String? leaderId,
  bool isOver,
  List<int> progress,
});

/// One kind of run on this device: the one that goes on, and [others].
///
/// A device has one of each kind. If a player has begun another one elsewhere,
/// before both met in the account, that one waits among the [others].
final class KeptRuns extends SyncPart {
  KeptRuns._(
    this._storage, {
    required this.name,
    required this.title,
    required this._runName,
    required this._about,
    String? slot,
    this._mode = .soloBot,
  }) : _matches = LocalMatchStore(_storage, slot: slot),
       _logs = MatchLogStore(_storage);

  /// The voyages.
  KeptRuns.voyage(AppStorage storage)
    : this._(
        storage,
        name: 'voyage',
        title: 'voyage',
        runName: 'voyage_run',
        slot: voyageSlot,
        about: (json) {
          final run = VoyageRun.fromJson(json);
          return (
            id: '${run.seed}/${run.leaderId}',
            label:
                'a ${run.isSurvival ? 'survival run' : 'voyage'} in sea '
                '${run.sea}, with ${_wins(run.wins)}',
            leaderId: run.leaderId,
            isOver: run.stop is VoyageOver,
            progress: [
              run.wins,
              run.sea,
              run.row,
              if (run.stop case BeforeFight(:final lost)) lost else 0,
            ],
          );
        },
      );

  /// The runs in the arena against bots.
  KeptRuns.arena(AppStorage storage)
    : this._(
        storage,
        name: 'arena',
        title: 'arena run',
        runName: 'arena_run',
        slot: arenaSlot,
        about: (json) {
          final run = ArenaRun.fromJson(json);
          return (
            id: '${run.seed}/${run.leaderId}',
            label:
                'an arena run with ${_wins(run.wins)} and '
                '${counted(run.losses, 'loss', 'losses')}',
            leaderId: run.leaderId,
            isOver: run.isOver,
            progress: [run.wins + run.losses, run.steps],
          );
        },
      );

  /// The tournaments against bots.
  KeptRuns.botTournament(AppStorage storage)
    : this._(
        storage,
        name: 'botTournament',
        title: 'tournament against bots',
        runName: 'bot_tournament',
        slot: botTournamentSlot,
        about: (json) {
          final run = BotTournament.fromJson(json);
          final rounds = run.tournament.rounds;
          return (
            id: '${run.seed}',
            label:
                'a tournament of ${counted(run.entrants.length, 'player')}, '
                'in round ${rounds.length}',
            leaderId: run.entrants.first.deck.leaderId,
            isOver: run.tournament.isOver,
            progress: [
              rounds.length,
              for (final round in rounds.reversed.take(1))
                round.pairings.fold(
                  0,
                  (sum, pairing) =>
                      sum + pairing.firstWins + pairing.secondWins,
                ),
            ],
          );
        },
      );

  /// The unfinished matches of [mode] with normal decks.
  KeptRuns.matches(AppStorage storage, TableMode mode)
    : this._(
        storage,
        name: 'match.${mode.name}',
        title: 'unfinished match',
        runName: null,
        about: null,
        mode: mode,
      );

  static String _wins(int count) => counted(count, 'win');

  final AppStorage _storage;
  @override
  final String name;

  /// What the player calls one of them, without "a".
  final String title;
  final String? _runName;
  final _About Function(_Json run)? _about;
  final TableMode _mode;
  final LocalMatchStore _matches;
  final MatchLogStore _logs;

  /// More would be a sign of something else.
  static const _mostOthers = 10;
  String get _othersName => 'others.$name';

  @override
  bool get isLive => true;

  KeptRun? _of({_Json? run, SavedLocalMatch? match}) {
    if (run == null && (match == null || _runName != null)) {
      return null;
    }
    final record = match?.record;
    final about = run == null
        ? (
            id: '${record!.matchId}/${record.seed}',
            label:
                'a match of ${record.p1Deck.name} against ${match!.p2Handle}',
            leaderId: null,
            isOver: false,
            progress: const <int>[],
          )
        : _about!(run);
    return KeptRun._(
      id: about.id,
      label: about.label,
      leaderId: about.leaderId,
      isOver: about.isOver,
      progress: [
        if (about.isOver) 1 else 0,
        ...about.progress,
        record?.actions.length ?? 0,
      ],
      run: run,
      match: match,
    );
  }

  KeptRun _fromJson(Object? json) {
    final {'run': run, 'match': match} = {
      'run': null,
      'match': null,
      ...json! as _Json,
    };
    return _of(
          run: run as _Json?,
          match: match == null ? null : .fromJson(match as _Json),
        ) ??
        (throw FormatException('Not a run', json));
  }

  /// The one that goes on here, or that is over and still shows its end. Throws
  /// if this version cannot read it.
  KeptRun? get current => _of(
    run: switch (_runName) {
      final name? => switch (_storage.read(name)) {
        final text? => jsonDecode(text) as _Json,
        null => null,
      },
      null => null,
    },
    match: _loadMatch(),
  );

  SavedLocalMatch? _loadMatch() {
    final match = _matches.load(_mode);
    return match == null && _matches.has(_mode)
        ? throw FormatException('This version cannot read the match', name)
        : match;
  }

  /// Whether [run] is a match that was played to its end here.
  bool _hasEnded(KeptRun run) {
    final record = run._match?.record;
    if (run._run != null || record == null) {
      return false;
    }
    bool isOfIt(String id) => id.endsWith('-${record.matchId}');
    return _logs.results().any((result) => isOfIt(result.id)) ||
        _logs.ids.where(isOfIt).any((id) => _logs.load(id)?.result != null);
  }

  /// Those that wait.
  List<KeptRun> get others => switch (_storage.read(_othersName)) {
    final text? => [
      for (final json in jsonDecode(text) as List) _fromJson(json),
    ],
    null => const [],
  };

  bool _writeOthers(List<KeptRun> others) {
    if (others.isEmpty) {
      _storage.remove(_othersName);
      return true;
    }
    return _storage.write(_othersName, jsonEncode(others));
  }

  bool _writeCurrent(KeptRun? run) {
    if (_runName case final name?) {
      if (run?._run case final json?) {
        if (!_storage.write(name, jsonEncode(json))) {
          return false;
        }
      } else {
        _storage.remove(name);
      }
    }
    if (run?._match case final match?) {
      return _matches.save(match);
    }
    if (_matches.load(_mode)?.record.matchId case final matchId?) {
      _matches.forget(_mode, matchId);
    }
    return true;
  }

  /// Goes on with the one of [others] called [id], and lets the current one
  /// wait. Returns `false`, and changes nothing, if the device has no room.
  bool switchTo(String id) {
    final now = current;
    final next = others.where((run) => run.id == id).firstOrNull;
    final rest = [
      for (final run in others)
        if (run.id != id) run,
      if (now != null && !now.isOver) now,
    ];
    return next != null && _write((current: next, others: rest));
  }

  /// Ends the one of [others] called [id] for good.
  void drop(String id) => _writeOthers([
    for (final run in others)
      if (run.id != id) run,
  ]);

  @override
  String? read() {
    final all = (current: current, others: others);
    return all.current == null && all.others.isEmpty ? null : _encode(all);
  }

  static String _encode(_All all) => jsonEncode({
    'current': ?all.current?.toJson(),
    if (all.others.isNotEmpty) 'others': all.others,
  });

  _All _decode(String text) {
    final json = jsonDecode(text) as _Json;
    return (
      current: switch (json['current']) {
        final current? => _fromJson(current),
        null => null,
      },
      others: [
        for (final other in json['others'] as List<Object?>? ?? const [])
          _fromJson(other),
      ],
    );
  }

  @override
  bool canRead(String text) {
    try {
      _decode(text);
      return true;
      // Whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return false;
    }
  }

  @override
  bool write(String? text) =>
      _write(text == null ? (current: null, others: const []) : _decode(text));

  /// Changes nothing if there is no room for all of it.
  bool _write(_All all) {
    final before = (current: current, others: others);
    // The others first, so that none is ever missing.
    if (_writeOthers(all.others) && _writeCurrent(all.current)) {
      return true;
    }
    // What was there before had room. The new ones make it first.
    _writeCurrent(null);
    _writeOthers(before.others);
    _writeCurrent(before.current);
    return false;
  }

  @override
  String? join(String? here, String there, {required bool isFirst}) {
    const none = (current: null, others: <KeptRun>[]);
    final a = here == null ? none : _decode(here);
    final b = _decode(there);
    // A match that was played to its end here is over, wherever it goes on.
    final theirs = switch (b.current) {
      final run? when !_hasEnded(run) => run,
      _ => null,
    };
    final mine = a.current;
    final current = mine == null || theirs == null
        ? mine ?? theirs
        : mine.id == theirs.id && theirs.isAhead(mine)
        ? theirs
        : mine;
    final waiting = <String, KeptRun>{};
    for (final run in [...a.others, ...b.others, ?theirs]) {
      if (run.isOver || run.id == current?.id) {
        continue;
      }
      final known = waiting[run.id];
      if (known == null || run.isAhead(known)) {
        waiting[run.id] = run;
      }
    }
    final all = (
      current: current,
      others: waiting.values.take(_mostOthers).toList(),
    );
    return all.current == null && all.others.isEmpty ? null : _encode(all);
  }
}

typedef _All = ({KeptRun? current, List<KeptRun> others});
