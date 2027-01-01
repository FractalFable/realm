import 'dart:convert';
import 'dart:math' show max;

import 'package:corsair_arena/corsair_arena.dart';
import 'package:corsair_backup/corsair_backup.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_learning/corsair_learning.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_tournaments/corsair_tournaments.dart';
import 'package:corsair_voyage/corsair_voyage.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'mode_match.dart';

/// Everything of the player that is on this device. What only this device
/// cares about, such as its sounds, and copies of what a server has, such as
/// its cards, are not in it.
///
/// Whoever keeps something new in [storage] that a player would miss adds a part
/// for it here.
List<BackupPart> corsairBackupParts({
  required AppStorage storage,
  required CardCatalog catalog,
  required DeckRepository decks,
  required CardListRepository cardLists,
  required PlayerLooks looks,
  required CardPictures cardPictures,
}) => [
  VoyageBackup(storage),
  ArenaBackup(storage),
  BotTournamentBackup(storage),
  LearningBackup(storage, packId: learningPackOf(catalog)),
  MatchesBackup(MatchLogStore(storage)),
  ReplayFlagsBackup(ReplayFlagStore(storage)),
  UnfinishedBackup(LocalMatchStore(storage), MatchLogStore(storage)),
  DecksBackup(decks, catalog),
  BotDecksBackup(BotDeckStore(storage), decks, catalog),
  CardListsBackup(cardLists),
  LooksBackup(looks),
  CardPicturesBackup(cardPictures),
];

typedef _Json = Map<String, Object?>;

/// The word after [counted] things.
String _are(int count) => count == 1 ? 'is' : 'are';

/// What [read] makes of [json]. One thing that is damaged, or from another
/// version, does not take the others along.
({T? value, bool isDamaged}) _tryRead<T>(
  Object? json,
  T Function(_Json json) read,
) {
  if (json == null) {
    return (value: null, isDamaged: false);
  }
  try {
    return (value: read(json as _Json), isDamaged: false);
    // Whatever is wrong with it.
    // ignore: avoid_catches_without_on_clauses
  } catch (_) {
    return (value: null, isDamaged: true);
  }
}

/// How it went with a match that was left in the middle.
enum _Unfinished { added, known, occupied, noRoom }

/// A match that was left in the middle, and the ID of its log.
typedef _Kept = ({SavedLocalMatch match, String? log});

_Kept _keptOf(_Json json) =>
    (match: .fromJson(json), log: json['log'] as String?);

/// The match of [mode] in [matches], for [_keptOf].
_Json? _keep(LocalMatchStore matches, TableMode mode, MatchLogStore logs) =>
    switch (matches.load(mode)) {
      final match? => {...match.toJson(), 'log': ?logs.logOf(match.record)?.id},
      null => null,
    };

/// Puts [kept] into [matches], unless there is one of its mode, or this device
/// has seen its end. Playing that one again would replace its log.
_Unfinished _restoreMatch(
  _Kept kept,
  LocalMatchStore matches,
  MatchLogStore logs,
) {
  final (:match, :log) = kept;
  if (matches.load(match.mode) case final here?) {
    return here.record.matchId == match.record.matchId ? .known : .occupied;
  }
  if (log != null && logs.hasEnded(log)) {
    return .known;
  }
  matches.save(match);
  return matches.load(match.mode) == null ? .noRoom : .added;
}

/// The voyage that goes on, its unfinished fight, and what earlier ones have
/// opened.
final class VoyageBackup(final AppStorage _storage) implements BackupPart {
  static const _otherVoyage =
      'The voyage in the backup was left out, because you are on another one '
      'now. Finish that first, and restore again.';

  late final _store = VoyageStore(_storage);
  late final _fights = LocalMatchStore(_storage, slot: voyageSlot);

  @override
  String get name => 'voyage';

  @override
  String get label => 'Voyage';

  static VoyageRun? _going(VoyageRun? run) =>
      run?.stop is VoyageOver ? null : run;

  @override
  Future<Result<Object?, String>> backUp() async {
    final progress = _store.loadProgress();
    final run = _going(_store.load());
    if (run == null && VoyageProgress().covers(progress)) {
      return const Ok(null);
    }
    return Ok({
      'progress': progress.toJson(),
      'run': ?run?.toJson(),
      if (run != null)
        'fight': ?_keep(_fights, .soloBot, MatchLogStore(_storage)),
    });
  }

  @override
  String? describe(Object json) {
    final {'progress': kept, 'run': going} = {'run': null, ...json as _Json};
    final progress = _tryRead(kept, VoyageProgress.fromJson);
    final run = _tryRead(going, VoyageRun.fromJson);
    final parts = [
      if (progress.value case final progress?) ...[
        if (progress.won > 0) 'won on level ${progress.won}',
        if (progress.leaders.isNotEmpty)
          '${counted(progress.leaders.length, 'special Leader')} beaten',
        if (progress.survived.values.fold(0, max) case final best when best > 0)
          'survival record of ${counted(best, 'win')}',
      ],
      if (_going(run.value) case final run?)
        'one under way in sea ${run.sea}, with ${counted(run.wins, 'win')}',
      if (progress.isDamaged || run.isDamaged) 'partly damaged',
    ];
    return parts.isEmpty ? null : 'Voyage: ${parts.join(', ')}';
  }

  @override
  Future<List<String>> restore(Object json) async {
    final parts = json as _Json;
    final progress = _tryRead(parts['progress'], VoyageProgress.fromJson);
    final run = _tryRead(parts['run'], VoyageRun.fromJson);
    final fight = _tryRead(parts['fight'], _keptOf);
    final news = [
      ?_restoreProgress(progress.value),
      ?_restoreRun(_going(run.value), fight.value),
      if (progress.isDamaged || run.isDamaged || fight.isDamaged)
        'Voyage: a part of it is damaged in the backup.',
    ];
    return news.isEmpty ? const ['Voyage: all of it was here.'] : news;
  }

  String? _restoreProgress(VoyageProgress? progress) {
    final here = _store.loadProgress();
    return progress == null || here.covers(progress)
        ? null
        : _store.saveProgress(here.joined(progress))
        ? 'What you reached on your voyages is back.'
        : 'This device has no room for what you reached on your voyages.';
  }

  String? _restoreRun(VoyageRun? run, _Kept? fight) {
    if (run == null) {
      return null;
    }
    final kept = _store.load();
    final here = _going(kept);
    final isSame = jsonEncode(here) == jsonEncode(run);
    if (kept != null && !isSame) {
      if (kept.seed == run.seed && kept.leaderId == run.leaderId) {
        return null; // It has gone on since, or is over.
      }
      if (here != null) {
        return _otherVoyage;
      }
    }
    if (here == null) {
      if (!_store.save(run)) {
        return 'This device has no room for the voyage that was under way.';
      }
      // A fight that is still here belongs to a voyage that is gone.
      _fights.forgetAll();
    }
    final result = fight == null
        ? null
        : _restoreMatch(fight, _fights, MatchLogStore(_storage));
    return switch (result) {
      .noRoom =>
        'This device has no room for the unfinished fight of your voyage. It '
            'starts again.',
      .added when isSame => 'The unfinished fight of your voyage is back.',
      _ when isSame => null,
      _ => 'The voyage that was under way is back.',
    };
  }
}

/// The arena run that goes on, its unfinished match, and the best result.
final class ArenaBackup(final AppStorage _storage) implements BackupPart {
  static const _otherRun =
      'The arena run in the backup was left out, because you are in another one '
      'now. Finish that first, and restore again.';

  late final _store = ArenaStore(_storage);
  late final _matches = LocalMatchStore(_storage, slot: arenaSlot);

  @override
  String get name => 'arena';

  @override
  String get label => 'Arena';

  static ArenaRun? _going(ArenaRun? run) =>
      run == null || run.isOver ? null : run;

  @override
  Future<Result<Object?, String>> backUp() async {
    final best = _store.loadBest();
    final run = _going(_store.load());
    if (run == null && best == null) {
      return const Ok(null);
    }
    return Ok({
      'best': ?best,
      'run': ?run?.toJson(),
      if (run != null)
        'match': ?_keep(_matches, .soloBot, MatchLogStore(_storage)),
    });
  }

  @override
  String? describe(Object json) {
    final {'best': best, 'run': going} = {
      'best': null,
      'run': null,
      ...json as _Json,
    };
    final run = _tryRead(going, ArenaRun.fromJson);
    String goingText(ArenaRun run) =>
        'one under way with ${counted(run.wins, 'win')} and '
        '${counted(run.losses, 'loss', 'losses')}';
    final parts = [
      if (best is int) 'best run with ${counted(best, 'win')}',
      if (_going(run.value) case final run?) goingText(run),
      if (run.isDamaged || best is! int?) 'partly damaged',
    ];
    return parts.isEmpty ? null : 'Arena: ${parts.join(', ')}';
  }

  @override
  Future<List<String>> restore(Object json) async {
    final parts = json as _Json;
    final best = parts['best'];
    final run = _tryRead(parts['run'], ArenaRun.fromJson);
    final match = _tryRead(parts['match'], _keptOf);
    final news = [
      ?_restoreBest(best is int ? best : null),
      ?_restoreRun(_going(run.value), match.value),
      if (run.isDamaged || match.isDamaged || best is! int?)
        'Arena: a part of it is damaged in the backup.',
    ];
    return news.isEmpty ? const ['Arena: all of it was here.'] : news;
  }

  String? _restoreBest(int? best) =>
      best == null || best <= (_store.loadBest() ?? -1)
      ? null
      : _store.saveBest(best)
      ? 'Your best result in the arena is back.'
      : 'This device has no room for your best result in the arena.';

  String? _restoreRun(ArenaRun? run, _Kept? match) {
    if (run == null) {
      return null;
    }
    final kept = _store.load();
    final here = _going(kept);
    final isSame = jsonEncode(here) == jsonEncode(run);
    if (kept != null && !isSame) {
      if (kept.seed == run.seed && kept.leaderId == run.leaderId) {
        return null; // It has gone on since, or is over.
      }
      if (here != null) {
        return _otherRun;
      }
    }
    if (here == null) {
      if (!_store.save(run)) {
        return 'This device has no room for the arena run that was under way.';
      }
      // A match that is still here belongs to a run that is gone.
      _matches.forgetAll();
    }
    final result = match == null
        ? null
        : _restoreMatch(match, _matches, MatchLogStore(_storage));
    return switch (result) {
      .noRoom =>
        'This device has no room for the unfinished match of your arena run. '
            'It starts again.',
      .added when isSame => 'The unfinished match of your arena run is back.',
      _ when isSame => null,
      _ => 'The arena run that was under way is back.',
    };
  }
}

/// The tournament against bots that goes on, and its unfinished game.
final class BotTournamentBackup(final AppStorage _storage)
    implements BackupPart {
  static const _otherRun =
      'The tournament against bots in the backup was left out, because you are '
      'in another one now. Finish that first, and restore again.';

  late final _store = BotTournamentStore(_storage);
  late final _matches = LocalMatchStore(_storage, slot: botTournamentSlot);

  @override
  String get name => 'botTournament';

  @override
  String get label => 'Bot Tournament';

  static BotTournament? _going(BotTournament? run) =>
      run == null || run.tournament.isOver ? null : run;

  @override
  Future<Result<Object?, String>> backUp() async =>
      Ok(switch (_going(_store.load())) {
        final run? => {
          'run': run.toJson(),
          'match': ?_keep(_matches, .soloBot, MatchLogStore(_storage)),
        },
        null => null,
      });

  @override
  String? describe(Object json) =>
      switch (_tryRead((json as _Json)['run'], BotTournament.fromJson).value) {
        final run? =>
          'Bot Tournament: one of ${counted(run.entrants.length, 'player')}, '
              'in round ${run.tournament.rounds.length}',
        null => 'Bot Tournament: damaged',
      };

  @override
  Future<List<String>> restore(Object json) async {
    final parts = json as _Json;
    final run = _going(_tryRead(parts['run'], BotTournament.fromJson).value);
    final match = _tryRead(parts['match'], _keptOf);
    if (run == null) {
      return const ['Bot Tournament: it is damaged in the backup.'];
    }
    final kept = _store.load();
    if (kept != null && kept.seed == run.seed) {
      // Unless it has gone on since, its game can be missing, such as after
      // signing out.
      final result = switch (match.value) {
        final match? when jsonEncode(kept) == jsonEncode(run) => _restoreMatch(
          match,
          _matches,
          MatchLogStore(_storage),
        ),
        _ => null,
      };
      return [
        switch (result) {
          .added =>
            'The unfinished game of your tournament against bots is back.',
          .noRoom =>
            'This device has no room for the unfinished game of your '
                'tournament against bots. It starts again.',
          _ => 'Bot Tournament: all of it was here.',
        },
      ];
    }
    if (_going(kept) != null) {
      return const [_otherRun];
    }
    if (!_store.save(run)) {
      return const ['This device has no room for the tournament against bots.'];
    }
    // A game that is still here belongs to a tournament that is gone.
    _matches.forgetAll();
    final result = switch (match.value) {
      final match? => _restoreMatch(match, _matches, MatchLogStore(_storage)),
      null => null,
    };
    return [
      'The tournament against bots is back.',
      if (match.isDamaged || result == .noRoom)
        'Its unfinished game did not come along. It starts again.',
    ];
  }
}

/// How far the player is on the learning paths of the built-in cards and of
/// those in [packId], and the match that goes on there.
final class LearningBackup(
  final AppStorage _storage, {
  required final String? packId,
}) implements BackupPart {
  late final _matches = LocalMatchStore(_storage, slot: learningSlot);

  @override
  String get name => 'learning';

  @override
  String get label => 'Learning Path';

  static List<({String? packId, LearningProgress? progress})> _read(
    Object json,
  ) => [
    for (final pack in (json as _Json)['packs']! as List<Object?>)
      if (pack case {'progress': final progress})
        (
          packId: pack['pack'] as String?,
          progress: _tryRead(progress, LearningProgress.fromJson).value,
        ),
  ];

  @override
  Future<Result<Object?, String>> backUp() async {
    final packs = [
      for (final id in {null, packId})
        if (LearningStore(_storage, packId: id).load() case final progress
            when !progress.isEmpty)
          {'pack': ?id, 'progress': progress.toJson()},
    ];
    return Ok(
      packs.isEmpty
          ? null
          : {
              'packs': packs,
              'match': ?_keep(_matches, .soloBot, MatchLogStore(_storage)),
            },
    );
  }

  @override
  String? describe(Object json) {
    final steps = _read(json)
        .fold(0, (sum, pack) => sum + (pack.progress?.stepsWon ?? 0));
    return steps == 0
        ? 'Learning Path: started'
        : 'Learning Path: ${counted(steps, 'step')} done';
  }

  @override
  Future<List<String>> restore(Object json) async {
    var isBack = false;
    var hasRoom = true;
    var isDamaged = false;
    // Those of other cards wait until the player has these cards again.
    for (final (:packId, :progress) in _read(json)) {
      if (progress == null) {
        isDamaged = true;
        continue;
      }
      final store = LearningStore(_storage, packId: packId);
      final here = store.load();
      final both = here.joined(progress);
      if (jsonEncode(both) != jsonEncode(here)) {
        store.save(both) ? isBack = true : hasRoom = false;
      }
    }
    final match = _tryRead((json as _Json)['match'], _keptOf);
    final result = switch (match.value) {
      final match? => _restoreMatch(match, _matches, MatchLogStore(_storage)),
      null => null,
    };
    final news = [
      if (isBack) 'Your progress on the Learning Path is back.',
      if (result == .added) 'Your unfinished match there is back.',
      if (!hasRoom || result == .noRoom)
        'Learning Path: this device has no room for all of it.',
      if (isDamaged || match.isDamaged)
        'Learning Path: a part of it is damaged in the backup.',
    ];
    return news.isEmpty ? const ['Learning Path: all of it was here.'] : news;
  }
}

/// The finished and unfinished matches that can be reviewed, and how those that
/// count in the win rates ended.
final class MatchesBackup(final MatchLogStore _logs) implements BackupPart {
  @override
  String get name => 'matches';

  @override
  String get label => 'Past matches';

  static ({List<Object?> logs, List<Object?> results}) _read(Object json) {
    final {'logs': logs, 'results': results} = json as _Json;
    return (logs: logs! as List<Object?>, results: results! as List<Object?>);
  }

  static String _matches(int count) =>
      counted(count, 'past match', 'past matches');

  static String _results(int count) =>
      '${counted(count, 'result')} for your win rates';

  @override
  Future<Result<Object?, String>> backUp() async {
    final logs = _logs.loadAll();
    final results = _logs.results();
    return Ok(
      logs.isEmpty && results.isEmpty
          ? null
          : {
              'logs': [for (final log in logs) log.toJson()],
              'results': [for (final result in results) result.toJson()],
            },
    );
  }

  @override
  String? describe(Object json) {
    final (:logs, :results) = _read(json);
    final parts = [
      if (logs.isNotEmpty) _matches(logs.length),
      if (results.isNotEmpty) _results(results.length),
    ];
    return parts.isEmpty ? null : parts.join(', ');
  }

  @override
  Future<List<String>> restore(Object json) async {
    final parts = _read(json);
    final logs = [
      for (final log in parts.logs) _tryRead(log, MatchRecord.fromJson).value,
    ];
    final results = [
      for (final result in parts.results)
        _tryRead(result, PlayedResult.fromJson).value,
    ];
    // First, because they are small, and stay for longer than the logs.
    final counted = _logs.restoreResults([
      ...results.nonNulls,
      for (final log in logs.nonNulls) ?PlayedResult.of(log),
    ]);
    final (:added, :known, :noRoom) = _logs.restore(logs.nonNulls);
    final unreadable = logs.where((log) => log == null).length;
    final lostResults = results.where((result) => result == null).length;
    return [
      if (added > 0) '${_matches(added)} ${_are(added)} back.',
      if (known > 0)
        '${_matches(known)} ${known == 1 ? 'was' : 'were'} still here.',
      if (noRoom > 0)
        '${_matches(noRoom)} too many. At most ${_logs.maxLogs} are kept.',
      if (unreadable > 0)
        '${_matches(unreadable)} cannot be read by this version of the app.',
      if (counted.added > 0)
        '${_results(counted.added)} ${_are(counted.added)} back.',
      if (counted.leftOut > 0)
        '${_results(counted.leftOut)} could not be added here.',
      if (lostResults > 0)
        '${_results(lostResults)} cannot be read by this version of the app.',
    ];
  }
}

/// The flags that the player has put into replays.
final class ReplayFlagsBackup(final ReplayFlagStore _flags)
    implements BackupPart {
  @override
  String get name => 'replayFlags';

  @override
  String get label => 'Flags in replays';

  static String _replays(int count) => 'Flags in ${counted(count, 'replay')}';

  @override
  Future<Result<Object?, String>> backUp() async {
    final all = _flags.loadAll();
    return Ok(all.isEmpty ? null : replayFlagsToJson(all));
  }

  @override
  String? describe(Object json) => switch (replayFlagsFromJson(json).length) {
    0 => null,
    final count => _replays(count),
  };

  @override
  Future<List<String>> restore(Object json) async {
    final (:added, :noRoom) = _flags.restore(replayFlagsFromJson(json));
    return [
      if (added > 0) '${_replays(added)} are back.',
      if (noRoom > 0) '${_replays(noRoom)} found no room on this device.',
      if (added == 0 && noRoom == 0) 'Flags in replays: all of them were here.',
    ];
  }
}

/// The normal matches on this device that go on, one of each mode.
final class UnfinishedBackup(
  final LocalMatchStore _matches,
  final MatchLogStore _logs,
) implements BackupPart {
  static final _modes = TableMode.values.where((mode) => mode.isLocal);

  @override
  String get name => 'unfinished';

  @override
  String get label => 'Unfinished matches';

  static List<({_Kept? value, bool isDamaged})> _read(Object json) => [
    for (final mode in _modes)
      if ((json as _Json)[mode.name] case final match?)
        _tryRead(match, _keptOf),
  ];

  static String _some(int count) =>
      counted(count, 'unfinished match', 'unfinished matches');

  @override
  Future<Result<Object?, String>> backUp() async {
    final json = {
      for (final mode in _modes) mode.name: ?_keep(_matches, mode, _logs),
    };
    return Ok(json.isEmpty ? null : json);
  }

  @override
  String? describe(Object json) => switch (_read(json).length) {
    0 => null,
    final count => _some(count),
  };

  @override
  Future<List<String>> restore(Object json) async {
    final results = <_Unfinished>[];
    var damaged = 0;
    for (final (:value, isDamaged: _) in _read(json)) {
      value == null
          ? damaged++
          : results.add(_restoreMatch(value, _matches, _logs));
    }
    int count(_Unfinished what) => results.where((r) => r == what).length;
    final added = count(.added);
    final occupied = count(.occupied);
    final noRoom = count(.noRoom);
    return [
      if (added > 0) '${_some(added)} ${_are(added)} back.',
      if (occupied > 0) '${_some(occupied)} left out, for another one here.',
      if (noRoom > 0) '${_some(noRoom)} found no room on this device.',
      if (damaged > 0) '${_some(damaged)} ${_are(damaged)} damaged.',
    ];
  }
}

/// The decks that the player has made or changed, here or in the account.
final class DecksBackup(final DeckRepository _decks, final CardCatalog _catalog)
    implements BackupPart {
  @override
  String get name => 'decks';

  @override
  String get label => 'Decks';

  /// The same for two decks with the same name and cards.
  static String _textOf(DeckList deck) => [
    deck.name,
    deck.leaderId,
    ...[for (final entry in deck.mainDeck) '${entry.count}x${entry.cardId}']
      ..sort(),
  ].join('\n');

  static List<Object?> _read(Object json) => json as List<Object?>;

  @override
  Future<Result<Object?, String>> backUp() async {
    final starters = {
      for (final StarterDeck(:deck) in _catalog.starterDecks) _textOf(deck),
    };
    return switch (await _decks.listDecks()) {
      Ok(:final value) => Ok(switch ([
        for (final deck in value)
          if (!starters.contains(_textOf(deck.toDeckList()))) deck.toJson(),
      ]) {
        [] => null,
        final decks => decks,
      }),
      Err(:final error) => Err(
        'Your decks could not be read. ${error.message}',
      ),
    };
  }

  @override
  String? describe(Object json) => switch (_read(json).length) {
    0 => null,
    final count => counted(count, 'deck'),
  };

  @override
  Future<List<String>> restore(Object json) async {
    final List<SavedDeckDto> present;
    switch (await _decks.listDecks()) {
      case Ok(:final value):
        present = value;
      case Err(:final error):
        return ['Your decks are not back. ${error.message}'];
    }
    final here = {for (final deck in present) _textOf(deck.toDeckList())};
    var added = 0;
    var known = 0;
    var failed = 0;
    String? problem;
    for (final json in _read(json)) {
      final DeckList deck;
      try {
        deck = SavedDeckDto.fromJson(json! as _Json).toDeckList();
        // Damaged. The others still count.
        // ignore: avoid_catches_without_on_clauses
      } catch (_) {
        failed++;
        problem ??= 'The backup is damaged there.';
        continue;
      }
      if (here.contains(_textOf(deck))) {
        known++;
        continue;
      }
      // As a new deck, because one with the same ID can have changed since.
      final result = await _decks.saveDeck(
        SaveDeckRequest(
          name: deck.name,
          leaderId: deck.leaderId,
          mainDeck: deck.mainDeck,
        ),
      );
      switch (result) {
        case Ok():
          added++;
          here.add(_textOf(deck));
        case Err(:final error):
          failed++;
          problem ??= error.message;
      }
    }
    return [
      if (added > 0) '${counted(added, 'deck')} ${_are(added)} back.',
      if (known > 0)
        '${counted(known, 'deck')} ${known == 1 ? 'was' : 'were'} still here.',
      if (failed > 0)
        '${counted(failed, 'deck')} ${_are(failed)} not back. $problem',
    ];
  }
}

/// The decks that the player has turned off for the bot.
final class BotDecksBackup(
  final BotDeckStore _store,
  final DeckRepository _decks,
  final CardCatalog _catalog,
) implements BackupPart {
  Future<List<SoloDeck>> _known() async => soloDecks(
    catalog: _catalog,
    saved: (await _decks.listDecks()).valueOrNull ?? const [],
    onlyLegal: false,
  );

  @override
  String get name => 'botDecks';

  @override
  String get label => 'Bot Decks';

  @override
  Future<Result<Object?, String>> backUp() async {
    final off = _store.loadKnown(await _known());
    return Ok(off.isEmpty ? null : off);
  }

  @override
  String? describe(Object json) => switch (BotDeckStore.decode(json).length) {
    0 => null,
    final count => '$label: $count turned off',
  };

  @override
  Future<List<String>> restore(Object json) async {
    final off = BotDeckStore.decode(json);
    final decks = await _known();
    if (_store.covers(off, decks)) {
      return const ['Bot Decks: all of it was here.'];
    }
    return [
      switch (_store.restore(off, decks)) {
        true => '$label: ${off.length} turned off again.',
        false => 'This device has no room for your choice of Bot Decks.',
        null => '$label: what you have chosen here stays.',
      },
    ];
  }
}

/// The cards that the player owns, wants, and plans to buy.
final class CardListsBackup(final CardListRepository _lists)
    implements BackupPart {
  @override
  String get name => 'cardLists';

  @override
  String get label => 'Card lists';

  static CardLists _read(Object json) =>
      CardListsDto.fromJson(json as _Json).lists;

  @override
  Future<Result<Object?, String>> backUp() async =>
      switch (await _lists.load()) {
        Ok(:final value) => Ok(
          value.lists.counts.isEmpty
              ? null
              : CardListsDto(lists: value.lists).toJson(),
        ),
        Err(:final error) => Err(
          'Your card lists could not be read. ${error.message}',
        ),
      };

  @override
  String? describe(Object json) => switch (_read(json).counts.length) {
    0 => null,
    final count => '${counted(count, 'card')} on your lists',
  };

  @override
  Future<List<String>> restore(Object json) async {
    return switch (await _lists.addMissing(_read(json))) {
      Ok(value: 0) => const ['Card lists: all of it was here.'],
      Ok(:final value) => [
        '${counted(value, 'card')} ${_are(value)} back on your lists.',
      ],
      Err(:final error) => ['Your card lists are not back. ${error.message}'],
    };
  }
}

/// The playmats, sleeves, arrow, and colors that the player has chosen, and
/// their own pictures.
final class LooksBackup(final PlayerLooks _looks) implements BackupPart {
  @override
  String get name => 'looks';

  @override
  String get label => 'Look of the table';

  static String _pictures(int count) => counted(count, 'own picture');

  /// The pictures in [json]. What is no list counts as a damaged one.
  static List<Object?> _read(Object json) =>
      switch ((json as _Json)['pictures']) {
        null => const [],
        final List<Object?> list => list,
        _ => const [<String, Object?>{}],
      };

  static final _id = RegExp(r'^[a-z0-9]{1,20}$');

  /// The ID [id], which becomes a part of a name in the storage.
  static String _checked(String id) =>
      _id.hasMatch(id) ? id : throw FormatException('No ID of a picture', id);

  @override
  Future<Result<Object?, String>> backUp() async {
    final pictures = [
      for (final (:id, :kind, :crop) in _looks.pictures)
        if (_looks.bytesOf(id) case final bytes?)
          {
            'id': id,
            'kind': kind.name,
            'crop': crop.toJson(),
            'file': base64Encode(bytes),
          },
    ];
    return Ok(
      pictures.isEmpty && _looks.look == const PlayerLook()
          ? null
          : {'look': _looks.look.toJson(), 'pictures': pictures},
    );
  }

  @override
  String? describe(Object json) => switch (_read(json).length) {
    0 => label,
    final count => '$label, with ${_pictures(count)}',
  };

  @override
  Future<List<String>> restore(Object json) async {
    final pictures = _read(json);
    final look = _tryRead((json as _Json)['look'], PlayerLook.fromJson);
    final counts = <AddedPicture, int>{};
    for (final picture in pictures) {
      final read = _tryRead(
        picture,
        (json) => (
          id: _checked(json['id']! as String),
          kind: LookKind.values.byName(json['kind']! as String),
          crop: PictureCrop.fromJson(json['crop']),
          bytes: base64Decode(json['file']! as String),
        ),
      ).value;
      final result = read == null
          ? AddedPicture.unreadable
          : (await _looks.add(
              read.bytes,
              read.kind,
              id: read.id,
              crop: read.crop,
            )).result;
      counts.update(result, (count) => count + 1, ifAbsent: () => 1);
    }
    // What the player has chosen here since stays.
    final stays =
        _looks.look != const PlayerLook() &&
        (look.value ?? const PlayerLook()) != _looks.look;
    var isBack = false;
    var hasRoom = true;
    if (look.value case final look? when _looks.look == const PlayerLook()) {
      final here = {for (final picture in _looks.pictures) picture.id};
      final next = look.ownPictures
          .where((picture) => !here.contains(picture.id))
          .fold(look, (look, picture) => look.without(picture.id));
      hasRoom = _looks.choose(next);
      isBack = hasRoom && next != const PlayerLook();
      if (!hasRoom) _looks.look = const PlayerLook();
    }
    final news = [
      if (isBack) 'Your playmats, sleeves, and colors are back.',
      if (stays) '$label: what you have chosen here stays.',
      if (!hasRoom)
        'This device has no room for your playmats, sleeves, and colors.',
      if (look.isDamaged) '$label: a part of it is damaged in the backup.',
      if (counts[AddedPicture.added] case final count?)
        '${_pictures(count)} ${_are(count)} back.',
      if (counts[AddedPicture.tooMany] case final count?)
        '${_pictures(count)} left out, because you have as many as fit.',
      if (counts[AddedPicture.noRoom] case final count?)
        '${_pictures(count)} found no room on this device.',
      if (counts[AddedPicture.unreadable] case final count?)
        '${_pictures(count)} ${_are(count)} damaged.',
    ];
    return news.isEmpty ? ['$label: all of it was here.'] : news;
  }
}

/// The pictures that the player has chosen for cards.
final class CardPicturesBackup(final CardPictures _pictures)
    implements BackupPart {
  /// For the pictures before they are text, which takes a third more. A browser
  /// reads files of up to 50 MB.
  static const _maxBytes = 20 * 1024 * 1024;

  @override
  String get name => 'cardPictures';

  @override
  String get label => 'Pictures of cards';

  static String _ofCards(int count) => '${counted(count, 'picture')} of cards';

  static List<Object?> _read(Object json) =>
      switch ((json as _Json)['pictures']) {
        final List<Object?> list => list,
        _ => const [],
      };

  @override
  Future<Result<Object?, String>> backUp() async {
    final files = <_Json>[];
    var total = 0;
    var left = 0;
    for (final number in _pictures.numbers) {
      final bytes = await _pictures.smallFileOf(number);
      if (bytes == null) continue;
      if (total + bytes.length > _maxBytes) {
        left++;
        continue;
      }
      total += bytes.length;
      files.add({
        'card': number,
        'file': base64Encode(bytes),
        if (_pictures.isMarked(number)) 'marked': true,
      });
    }
    return Ok(
      files.isEmpty && left == 0 ? null : {'pictures': files, 'left': left},
    );
  }

  @override
  String? describe(Object json) => switch ((json as _Json)['left']) {
    final int left when left > 0 && _read(json).isEmpty =>
      'No ${label.toLowerCase()}: $left did not fit',
    final int left when left > 0 =>
      '${_ofCards(_read(json).length)}, without $left more that did not fit',
    _ => _ofCards(_read(json).length),
  };

  @override
  Future<List<String>> restore(Object json) async {
    await _pictures.refresh();
    var added = 0;
    var known = 0;
    var full = 0;
    var damaged = 0;
    for (final picture in _read(json)) {
      final read = _tryRead(picture, (json) {
        final number = json['card']! as String;
        return cardNumberPattern.hasMatch(number)
            ? (
                number: number.toUpperCase(),
                bytes: base64Decode(json['file']! as String),
                isMarked: json['marked'] == true,
              )
            : throw FormatException('No number of a card', number);
      }).value;
      if (read == null) {
        damaged++;
      } else if (_pictures.imageOf(read.number) != null) {
        known++;
      } else {
        switch (await _pictures.add(read.number, read.bytes)) {
          case .added:
            added++;
            _pictures.mark(read.number, isMarked: read.isMarked);
          case .noRoom:
            full++;
          case _:
            damaged++;
        }
      }
    }
    return [
      if (added > 0) '${_ofCards(added)} ${_are(added)} back.',
      if (full > 0) '${_ofCards(full)} found no room on this device.',
      if (damaged > 0) '${_ofCards(damaged)} ${_are(damaged)} damaged.',
      if (known > 0) '$label: what is here stays.',
      if (added + known + full + damaged == 0)
        '$label: there is none in the backup.',
    ];
  }
}
