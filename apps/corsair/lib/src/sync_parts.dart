import 'dart:convert';
import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_sync/corsair_sync.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_training/corsair_training.dart';
import 'package:realm_client/realm_client.dart';

import 'kept_runs.dart';
import 'mode_match.dart';

/// Everything that a player has on all of their devices, apart from what has
/// endpoints of its own: decks, card lists, and what happens online.
///
/// Whoever keeps something new in [storage] that a player would miss adds a part
/// for it here, and one in `corsairBackupParts`.
List<SyncPart> corsairSyncParts(
  AppStorage storage, {
  required String? packId,
}) => [
  // First how matches ended, because that says which ones do not go on.
  _TextPart(
    storage,
    name: 'results',
    key: 'match_results',
    check: _readResults,
    merge: _joinResults,
  ),
  _TextPart(
    storage,
    name: 'voyage.progress',
    key: 'voyage_progress',
    check: (text) => VoyageProgress.fromJson(_object(text)),
    merge: (here, there) => jsonEncode(
      VoyageProgress.fromJson(_object(here))
          .joined(.fromJson(_object(there)))
          .toJson(),
    ),
  ),
  _TextPart(
    storage,
    name: 'arena.best',
    key: 'arena_best',
    check: int.parse,
    merge: (here, there) => '${max(int.parse(here), int.parse(there))}',
  ),
  for (final id in {null, packId}) ...[
    _TextPart(
      storage,
      name: id == null ? 'learning' : 'learning.$id',
      key: id == null ? 'learning_progress' : 'learning_progress.$id',
      check: (text) => LearningProgress.fromJson(_object(text)),
      merge: (here, there) => jsonEncode(
        LearningProgress.fromJson(_object(here))
            .joined(.fromJson(_object(there)))
            .toJson(),
      ),
    ),
  ],
  _TextPart(
    storage,
    name: 'learning.match',
    key: 'local_match.$learningSlot.${TableMode.soloBot.name}',
    isLive: true,
    check: (text) => SavedLocalMatch.fromJson(_object(text)),
    // It is one lesson, which can begin again.
    merge: (here, there) => here,
  ),
  ...corsairKeptRuns(storage),
  _TextPart(
    storage,
    name: 'replayFlags',
    key: 'replay_flags',
    check: (text) => replayFlagsFromJson(jsonDecode(text)),
    merge: (here, there) => _joinMaps(
      here,
      there,
      (_, here, there) => replayFlagsToJson({
        '': ReplayFlags([
          ...replayFlagsFromJson({'': there})['']?.all ?? const [],
          ...replayFlagsFromJson({'': here})['']?.all ?? const [],
        ]),
      })['']!,
    ),
  ),
  _TextPart(
    storage,
    name: 'findings',
    key: 'match_findings',
    check: _object,
    merge: (here, there) => _joinMaps(here, there, (_, here, there) {
      final mine = MatchFindings.fromJson(here! as _Json);
      final theirs = MatchFindings.fromJson(there! as _Json);
      // Another bot can have found other moves in the same match.
      return jsonEncode(mine.moves) != jsonEncode(theirs.moves)
          ? here
          : MatchFindings(
              decisions: mine.decisions,
              moves: mine.moves,
              solved: {...mine.solved, ...theirs.solved},
            ).toJson();
    }),
  ),
  _TextPart(
    storage,
    name: 'botDecks',
    key: 'bot_decks_off',
    check: (text) => BotDeckStore.decode(jsonDecode(text)),
    // At first, a deck is off if it is off on either side.
    merge: (here, there) => _joinMaps(here, there, (_, here, _) => here),
    isChoice: true,
  ),
  _TextPart(
    storage,
    name: 'look',
    key: 'look',
    check: (text) => PlayerLook.fromJson(_object(text)),
    merge: _joinLooks,
    isChoice: true,
    belongsToDevice: true,
  ),
  _SettingsPart(storage),
];

/// The runs and matches that go on, each of which can have others that wait.
List<KeptRuns> corsairKeptRuns(AppStorage storage) => [
  .voyage(storage),
  .arena(storage),
  .botTournament(storage),
  for (final mode in TableMode.values)
    if (mode.isLocal) .matches(storage, mode),
];

typedef _Json = Map<String, Object?>;

_Json _object(String text) => jsonDecode(text) as _Json;

/// The entries of both, and of those that both have what [join] makes of them.
/// Those of the account come first, because the last ones are the newest.
String _joinMaps(
  String here,
  String there,
  Object? Function(String key, Object? here, Object? there) join,
) {
  final mine = _object(here);
  final theirs = _object(there);
  return jsonEncode({
    for (final MapEntry(:key, :value) in theirs.entries)
      if (!mine.containsKey(key)) key: value,
    for (final MapEntry(:key, :value) in mine.entries)
      key: theirs.containsKey(key) ? join(key, value, theirs[key]) : value,
  });
}

List<PlayedResult> _readResults(String text) => [
  for (final json in jsonDecode(text) as List<Object?>)
    PlayedResult.fromJson(json! as _Json),
];

String _joinResults(String here, String there) {
  final all = {
    for (final result in [..._readResults(there), ..._readResults(here)])
      result.id: result,
  }.values.toList()..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  return jsonEncode([
    for (final result in all.skip(max(0, all.length - PlayedResult.maxCount)))
      result.toJson(),
  ]);
}

/// The look of the account, with what only this device has chosen.
String _joinLooks(String here, String there) {
  final mine = _object(here);
  final theirs = _object(there);
  final leaders = {
    for (final look in [mine, theirs])
      if (look['leaders'] case final _Json leaders) ...leaders,
  };
  return jsonEncode({
    ...mine,
    ...theirs,
    if (leaders.isNotEmpty) 'leaders': leaders,
  });
}

/// One text in the storage of the device.
final class _TextPart(
  final AppStorage _storage, {
  @override required final String name,
  required final String _key,

  /// Throws if the text is something else.
  required final Object? Function(String text) _check,
  required final String Function(String here, String there) _merge,
  @override final bool isLive = false,

  /// Whether the last choice counts once both sides know each other. One can
  /// also be to have nothing any more.
  final bool _isChoice = false,
  @override final bool belongsToDevice = false,
}) extends SyncPart {
  @override
  String? read() {
    final text = _storage.read(_key);
    if (text != null) {
      _check(text);
    }
    return text;
  }

  @override
  bool canRead(String text) {
    try {
      _check(text);
      return true;
      // Whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return false;
    }
  }

  @override
  String? join(String? here, String there, {required bool isFirst}) =>
      _isChoice && !isFirst
      ? here
      : here == null
      ? there
      : _merge(here, there);

  @override
  bool write(String? text) {
    if (text == null) {
      _storage.remove(_key);
      return true;
    }
    return _storage.write(_key, text);
  }
}

/// What the player has chosen at the table. How loud a device is and what its
/// window looks like stays with the device.
final class const _SettingsPart(final AppStorage _storage) extends SyncPart {
  static const _keys = [
    'coach',
    'coach_online',
    'teacher',
    'teacher_told',
    'sort.hand',
    'sort.trash',
    'log.pictures',
    'sharing.off',
  ];

  @override
  String get name => 'settings';

  @override
  String? read() {
    final all = {for (final key in _keys) key: ?_storage.read(key)};
    return all.isEmpty ? null : jsonEncode(all);
  }

  static Map<String, String> _decode(String text) =>
      _object(text).cast<String, String>();

  @override
  bool canRead(String text) {
    try {
      return _decode(text).values.every((value) => value.isNotEmpty);
      // Whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return false;
    }
  }

  /// At first, the choices of both. Later, the last one counts.
  @override
  String join(String? here, String there, {required bool isFirst}) =>
      here == null
      ? there
      : isFirst
      ? jsonEncode({..._decode(here), ..._decode(there)})
      : here;

  @override
  bool write(String? text) {
    final all = text == null ? const <String, String>{} : _decode(text);
    var hasRoom = true;
    for (final key in _keys) {
      if (all[key] case final value?) {
        hasRoom &= _storage.write(key, value);
      } else {
        _storage.remove(key);
      }
    }
    return hasRoom;
  }
}
