import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:meta/meta.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'remote_saves.dart';
import 'sync_part.dart';
import 'sync_status.dart';
import 'watched_app_storage.dart';

/// What a device knew about a save when both sides were last the same: its
/// revision in the account, and the [SyncPart.mark] here.
typedef _Seen = ({int revision, String? mark});

/// Keeps the [parts] and [shelves] of this device and those of the account the
/// same.
///
/// The device always has all of it, so everything works without a connection.
/// If only one side has changed since last time, the other one gets that. If
/// both have, [SyncPart.join] decides.
final class AccountSync({
  required final RemoteSaves remote,

  /// Keeps what this device has seen of the account.
  required final AppStorage storage,

  /// Who is signed in.
  required final String? Function() accountId,

  /// In this order, so that one can need what comes before it.
  required final List<SyncPart> parts,

  /// Called with the names of what has come from the account.
  required final void Function(Set<String> names) onChanged,
  final List<SyncShelf> shelves = const [],

  /// Whether a match is open on this device. Nothing changes under it, and only
  /// what [SyncPart.isLive] goes to the account.
  final bool Function() isPlaying = _never,

  /// Called with each new status.
  final void Function(SyncStatus status)? onStatus,

  /// How long a change waits for others.
  final Duration pause = const Duration(seconds: 2),
  final Duration pauseInMatch = const Duration(seconds: 10),

  /// How long to wait after the server was not there.
  final Duration retryAfter = const Duration(minutes: 1),
}) {
  static bool _never() => false;
  static const _stateName = '${syncNamePrefix}state';
  static String _leftName(String account) => '${syncNamePrefix}left.$account';

  /// Most characters to ask for at once.
  static const _batchLength = 2000000;

  /// What found no room here, and what the server did not take. Nobody tries
  /// these again until they change or the app starts again, because they can be
  /// large.
  final _noRoomFor = <String, _Seen>{};
  final _refused = <String, ({String? mark, String message})>{};

  Future<void>? _running;
  bool _isAgain = false;
  bool _isClosed = false;
  Timer? _timer;

  /// Whether the last look ended without an answer.
  bool _isOffline = false;
  bool _isTooOld = false;
  bool _isDeviceFull = false;
  String? _refusal;
  bool _hasFinished = false;

  /// Something on this device has changed.
  void changed() {
    if (_isClosed || _timer != null || accountId() == null) {
      return;
    }
    _timer = Timer(isPlaying() ? pauseInMatch : pause, () {
      _timer = null;
      unawaited(sync());
    });
  }

  /// Makes both sides the same now. Never fails: what does not work is tried
  /// again later.
  Future<void> sync() {
    if (_isClosed) {
      return Future.value();
    }
    if (_running case final running?) {
      _isAgain = true;
      return running;
    }
    return _running = _run().whenComplete(() => _running = null);
  }

  Future<void> _run() async {
    do {
      _isAgain = false;
      _timer?.cancel();
      _timer = null;
      final account = accountId();
      if (account == null) {
        _hasFinished = false;
        _say(const SyncSignedOut());
        return;
      }
      if (!_hasFinished) {
        _say(const SyncStarting());
      }
      final came = <String>{};
      try {
        await _syncFor(account, came);
        _isOffline = false;
        _hasFinished = true;
      } on _Stopped catch (stopped) {
        _isOffline = stopped.isOffline;
      } finally {
        if (came.isNotEmpty && !_isClosed) {
          onChanged(came);
        }
      }
    } while (_isAgain && !_isOffline && !_isClosed);
    if (_isClosed) {
      return;
    }
    if (_isOffline) {
      _say(const SyncWaiting());
      _timer ??= Timer(retryAfter, () {
        _timer = null;
        unawaited(sync());
      });
    } else if (accountId() == null) {
      _say(const SyncSignedOut());
    } else {
      _say(
        _isTooOld || _isDeviceFull || _refusal != null
            ? SyncIncomplete(
                isTooOld: _isTooOld,
                isDeviceFull: _isDeviceFull,
                refusal: _refusal,
              )
            : const SyncDone(),
      );
    }
  }

  void _say(SyncStatus status) {
    if (!_isClosed) {
      onStatus?.call(status);
    }
  }

  /// Ends all of it.
  void close() {
    _isClosed = true;
    _timer?.cancel();
  }

  /// Whether the player is signing out. What the app forgets then must not look as
  /// if they had deleted it.
  bool _isLeaving = false;

  /// What [beforeSignOut] found, until it is clear whether the player signed out.
  ({Map<String, String?> marks, String? left})? _before;

  /// Before the player signs out: gives the account what it does not have yet.
  /// What does not get there stays on this device for the next time that they
  /// sign in, because the app forgets their matches. Returns `false` if it has no
  /// room for that, and the app must not forget them. [signedOut] or
  /// [staysSignedIn] has to follow.
  Future<bool> beforeSignOut({
    Duration patience = const Duration(seconds: 5),
  }) async {
    final account = accountId();
    if (account == null) {
      return true;
    }
    await sync().timeout(patience, onTimeout: () {});
    _isLeaving = true;
    if (_readState().owner == account) {
      final left = storage.read(_leftName(account));
      _before = (marks: await _marks(), left: left);
      return await _setAside(account);
    }
    return true;
  }

  /// The player is still signed in, because the server was not there.
  void staysSignedIn() {
    if ((_before, accountId()) case ((:final left, marks: _), final account?)) {
      _write(_leftName(account), left);
    }
    _before = null;
    _isLeaving = false;
    changed();
  }

  /// After the player has signed out: what the app has forgotten is not gone
  /// from the account.
  Future<void> signedOut() async {
    final before = _before?.marks;
    _before = null;
    if (before == null) {
      // What is here belongs to somebody else, see [makeWayFor].
      _isLeaving = false;
      return;
    }
    final now = await _marks();
    final state = _readState();
    _writeState(
      _State(state.owner, {
        for (final MapEntry(:key, :value) in state.seen.entries)
          if (before.containsKey(key) && before[key] == now[key]) key: value,
      }),
    );
    _isLeaving = false;
  }

  /// The [SyncPart.mark] of all that is here and can be read.
  Future<Map<String, String?>> _marks() async {
    final marks = <String, String?>{};
    final names = {
      for (final part in await _partsHere()) part.name,
      ..._readState().seen.keys,
    };
    for (final name in names) {
      await _try(() async => marks[name] = await _partOf(name)?.mark());
    }
    return marks;
  }

  /// Before the app forgets everything because [account] has signed in, and not
  /// the player whose things are here: keeps what the other account does not
  /// have. Returns `false` if something has no room. Then it has to stay.
  Future<bool> makeWayFor(String account) async {
    final owner = _readState().owner;
    return owner == null || owner == account || await _clear(owner);
  }

  /// Gives the account of the player who signs in next what is here now only if
  /// it is the same player, or if it belonged to nobody.
  Future<void> _takeOver(String account) async {
    final owner = _readState().owner;
    if (owner == account) {
      await _bringBack(account);
      return;
    }
    if (isPlaying()) {
      throw const _Stopped(isOffline: false); // Once the match is over.
    }
    if (owner != null && !await _clear(owner)) {
      throw const _Stopped(isOffline: false);
    }
    _noRoomFor.clear();
    _refused.clear();
    _writeState(_State(account, const {}));
    await _bringBack(account);
  }

  /// Takes everything of [owner] from this device, after it has kept what their
  /// account does not have. Returns `false`, and takes nothing, if it cannot keep
  /// all of that.
  Future<bool> _clear(String owner) async {
    if (!await _setAside(owner)) {
      return false;
    }
    for (final part in await _partsHere()) {
      if (!part.belongsToDevice) {
        await _try(() async => await part.write(null));
      }
    }
    _writeState(const _State(null, {}));
    return true;
  }

  /// Keeps what the account of [owner] does not have. Returns whether all that
  /// does not stay here anyway is safe.
  Future<bool> _setAside(String owner) async {
    final left = _readLeft(owner);
    final seen = _readState().seen;
    var isSafe = true;
    // The shelves last, which can take more room than there is.
    for (final part in (await _partsHere()).reversed) {
      var isKept = part.belongsToDevice;
      await _try(() async {
        final mark = await part.mark();
        if (mark == null || mark == seen[part.name]?.mark) {
          isKept = true;
          return;
        }
        final text = (await _read(part, mark))!;
        final before = left[part.name];
        left[part.name] = before != null && part.canRead(before)
            ? part.join(text, before, isFirst: true) ?? text
            : text;
        if (_write(_leftName(owner), jsonEncode(left))) {
          isKept = true;
          return;
        }
        if (!isKept) _isDeviceFull = true;
        left
          ..remove(part.name)
          ..addAll({part.name: ?before});
      });
      if (!isKept) {
        // Without a full device, this version cannot read it.
        _isTooOld = !_isDeviceFull;
        isSafe = false;
      }
    }
    return isSafe;
  }

  /// Writes [text], or removes what was there, unless that is the same.
  bool _write(String name, String? text) {
    if (text == storage.read(name)) {
      return true;
    }
    if (text != null) {
      return storage.write(name, text);
    }
    storage.remove(name);
    return true;
  }

  Future<void> _bringBack(String account) async {
    final left = _readLeft(account);
    if (left.isEmpty || isPlaying()) {
      return;
    }
    for (final MapEntry(key: name, value: text) in {...left}.entries) {
      await _try(() async {
        final part = _partOf(name);
        if (part == null || !part.canRead(text)) {
          return;
        }
        final here = await part.read();
        final joined = part.join(here, text, isFirst: true);
        if (joined == here || await part.write(joined)) {
          left.remove(name);
        }
      });
    }
    _write(_leftName(account), left.isEmpty ? null : jsonEncode(left));
  }

  Map<String, String> _readLeft(String account) {
    try {
      return {
        ...(jsonDecode(storage.read(_leftName(account)) ?? '{}') as Map)
            .cast<String, String>(),
      };
      // Whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return {};
    }
  }

  /// A part that is damaged, or from another version, does not take the others
  /// along.
  Future<void> _try(Future<void> Function() run) async {
    try {
      await run();
    } on _Stopped {
      rethrow;
      // Whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      // It stays as it is, on both sides.
    }
  }

  SyncPart? _partOf(String name) {
    for (final part in parts) {
      if (part.name == name) {
        return part;
      }
    }
    for (final shelf in shelves) {
      if (name.startsWith(shelf.prefix)) {
        return shelf.partOf(name);
      }
    }
    return null;
  }

  /// The shelves that did not say what they have. Nothing is known of theirs.
  Set<String> _closedShelves = const {};

  Future<List<SyncPart>> _partsHere() async {
    final closed = <String>{};
    final here = <SyncPart>[];
    for (final shelf in shelves) {
      closed.add(shelf.prefix);
      await _try(() async {
        here.addAll([
          for (final name in [...await shelf.names()]) ?shelf.partOf(name),
        ]);
        closed.remove(shelf.prefix);
      });
    }
    _closedShelves = closed;
    return [...here, ...parts];
  }

  /// Throws if the answer that was just waited for is of no use any more.
  void _check(String account) {
    if (_isClosed || _isLeaving || accountId() != account) {
      throw const _Stopped(isOffline: false);
    }
  }

  T _valueOf<T>(ApiResult<T> result) => switch (result) {
    Ok(:final value) => value,
    Err() => throw const _Stopped(isOffline: true),
  };

  Future<void> _syncFor(String account, Set<String> came) async {
    _isTooOld = false;
    _isDeviceFull = false;
    _refusal = null;
    _check(account);
    await _takeOver(account);
    // After a conflict it looks again. Three devices at once are rare.
    for (var round = 0; round < 3; round++) {
      final listed = {
        for (final save in _valueOf(await remote.list())) save.name: save,
      };
      _check(account);
      if (!await _compare(account, listed, came)) {
        await _tidy(account, listed);
        return;
      }
    }
    _isAgain = false;
    changed();
  }

  /// Goes through everything that either side has. Returns whether another
  /// device was faster somewhere.
  Future<bool> _compare(
    String account,
    Map<String, SaveInfoDto> listed,
    Set<String> came,
  ) async {
    final here = await _partsHere();
    final known = {for (final part in here) part.name};
    bool isOnlyHere(SyncPart part) =>
        !listed.containsKey(part.name) && !parts.contains(part);
    final all = [
      // A shelf can let old ones go for those that come.
      ...here.where(isOnlyHere),
      // Those that only other devices have, before the [parts] that need them.
      for (final name in {...listed.keys, ..._readState().seen.keys})
        if (!known.contains(name) && !_closedShelves.any(name.startsWith))
          ?_partOf(name),
      for (final part in here)
        if (!isOnlyHere(part)) part,
    ];
    final isPlaying = this.isPlaying();
    var wasFaster = false;
    var batch = <(SyncPart, SaveInfoDto?)>[];
    var length = 0;

    Future<void> finish() async {
      final texts = await _fetch(account, [
        for (final (part, info) in batch)
          if (info != null) part.name,
      ]);
      for (final (part, info) in batch) {
        final save = texts[part.name];
        if (info != null && save == null) {
          continue; // It is gone since.
        }
        await _try(() async {
          wasFaster |= await _one(account, part, save, came);
        });
      }
      batch = [];
      length = 0;
    }

    for (final part in all) {
      final info = listed[part.name];
      if (info != null && info.format > part.format) {
        _isTooOld = true;
        continue;
      }
      if (isPlaying && !part.isLive) {
        continue;
      }
      if (await _isWithoutRoom(part, info)) {
        _isDeviceFull = true;
        continue;
      }
      final seen = _readState().seen[part.name];
      if (info == null && (seen?.revision ?? 0) > 0) {
        // The server has lost it, or has forgotten that it was deleted. This
        // device gives it back, rather than lose it, too.
        _see(part.name, null);
      }
      final needsText = info != null && info.revision != seen?.revision;
      batch.add((part, needsText ? info : null));
      length += needsText ? info.size ?? 0 : 0;
      if (length > _batchLength || batch.length == maxSavesAtOnce) {
        await finish();
      }
    }
    await finish();
    return wasFaster;
  }

  /// Whether the same as now found no room the last time.
  Future<bool> _isWithoutRoom(SyncPart part, SaveInfoDto? info) async {
    final tried = _noRoomFor[part.name];
    var isSame = false;
    if (tried != null && tried.revision == info?.revision) {
      await _try(() async => isSame = tried.mark == await part.mark());
    }
    return isSame;
  }

  Future<Map<String, SaveDto>> _fetch(
    String account,
    List<String> names,
  ) async {
    final found = <String, SaveDto>{};
    var missing = names;
    while (missing.isNotEmpty) {
      final answer = _valueOf(await remote.get(missing));
      _check(account);
      if (answer.isEmpty) {
        break;
      }
      found.addAll({for (final save in answer) save.name: save});
      missing = [
        for (final name in missing)
          if (!found.containsKey(name)) name,
      ];
    }
    return found;
  }

  /// Makes both sides of [part] the same. [fetched] is what the account has if this
  /// device has not seen that yet. Returns whether another device was faster.
  Future<bool> _one(
    String account,
    SyncPart part,
    SaveDto? fetched,
    Set<String> came,
  ) async {
    _check(account);
    final known = _readState().seen[part.name];
    // Another tab can have seen it meanwhile.
    final save = fetched?.revision == known?.revision ? null : fetched;
    // A server with an old backup has an older one. Then neither side counts as
    // the newer one.
    final seen = save != null && known != null && save.revision < known.revision
        ? null
        : known;
    final mark = await part.mark();
    final hasChanged = seen == null
        ? mark != null
        : mark != seen.mark && !(mark == null && part.staysInAccount);
    if (save == null) {
      return hasChanged &&
          await _put(
            account,
            part,
            await _read(part, mark),
            mark,
            base: known?.revision ?? 0,
          );
    }
    final SaveDto(data: there, :revision) = save;
    if (there != null && !part.canRead(there)) {
      _isTooOld = true;
      return false;
    }
    if (isPlaying()) {
      return false; // Once the match is over.
    }
    if (!hasChanged) {
      if (there == null && (mark == null || part.staysHere)) {
        _see(part.name, (revision: revision, mark: mark));
      } else if (await part.write(there) || part.staysInAccount) {
        _see(part.name, (revision: revision, mark: await part.mark()));
        came.add(part.name);
      } else {
        _isDeviceFull = true;
        _noRoomFor[part.name] = (revision: revision, mark: mark);
      }
      return false;
    }
    final here = await _read(part, mark);
    if (there == null || here == there) {
      if (here != there) {
        return await _put(account, part, here, mark, base: revision);
      }
      _see(part.name, (revision: revision, mark: mark));
      return false;
    }
    final joined = part.join(here, there, isFirst: seen == null);
    if (joined != here) {
      if (!await part.write(joined)) {
        _isDeviceFull = true;
        _noRoomFor[part.name] = (revision: revision, mark: mark);
        return false;
      }
      came.add(part.name);
    }
    final next = await part.mark();
    if (joined == there) {
      _see(part.name, (revision: revision, mark: next));
      return false;
    }
    return await _put(account, part, joined, next, base: revision);
  }

  /// What this device has of [part]. Throws if it has something that is not to be
  /// read, which must not look as if it was deleted.
  Future<String?> _read(SyncPart part, String? mark) async {
    final text = await part.read();
    return text == null && mark != null
        ? throw FormatException('It cannot be read', part.name)
        : text;
  }

  /// Gives the account [text], which has the [mark]. Returns whether another
  /// device was faster.
  Future<bool> _put(
    String account,
    SyncPart part,
    String? text,
    String? mark, {
    required int base,
  }) async {
    final name = part.name;
    if (text == null && base == 0) {
      _see(name, null);
      return false;
    }
    if (_refused[name] case (mark: final old, :final message)
        when old == mark) {
      _refusal ??= message;
      return false;
    }
    _check(account);
    final result = await remote.put(
      PutSaveRequest(name: name, base: base, format: part.format, data: text),
    );
    _check(account);
    switch (result) {
      case Ok(:final value):
        _see(name, (revision: value.revision, mark: mark));
        return false;
      case Err(error: ApiError(code: .conflict)):
        return true;
      case Err(error: ApiError(code: .validationFailed, :final message)):
        _refusal ??= message;
        _refused[name] = (mark: mark, message: message);
        return false;
      case Err():
        throw const _Stopped(isOffline: true);
    }
  }

  /// Takes those from the account that are more than it keeps.
  Future<void> _tidy(String account, Map<String, SaveInfoDto> listed) async {
    if (isPlaying()) {
      return;
    }
    final seen = _readState().seen;
    for (final shelf in shelves) {
      final most = shelf.mostInAccount;
      if (most == null) {
        continue;
      }
      final revisions = {
        for (final save in listed.values)
          if (save.name.startsWith(shelf.prefix) && save.size != null)
            save.name: save.revision,
        for (final MapEntry(:key, :value) in seen.entries)
          if (key.startsWith(shelf.prefix) && !listed.containsKey(key))
            key: value.revision,
      };
      final oldest = revisions.keys.toList()
        ..sort((a, b) => revisions[a]!.compareTo(revisions[b]!));
      for (final name in oldest.take(max(0, oldest.length - most))) {
        if (shelf.partOf(name) case final part?) {
          final mark = seen[name]?.mark;
          await _put(account, part, null, mark, base: revisions[name]!);
        }
      }
    }
  }

  void _see(String name, _Seen? seen) {
    // Another tab can have noted something meanwhile.
    final state = _readState();
    _writeState(
      _State(state.owner, {
        for (final MapEntry(:key, :value) in state.seen.entries)
          if (key != name) key: value,
        name: ?seen,
      }),
    );
  }

  _State _readState() {
    try {
      return _State.fromJson(
        jsonDecode(storage.read(_stateName)!) as Map<String, Object?>,
      );
      // None yet, or damaged. Then both sides are joined again.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return const _State(null, {});
    }
  }

  void _writeState(_State state) =>
      storage.write(_stateName, jsonEncode(state.toJson()));
}

@immutable
final class const _State(final String? owner, final Map<String, _Seen> seen) {
  factory _State.fromJson(Map<String, Object?> json) =>
      _State(json['owner'] as String?, {
        for (final MapEntry(:key, :value)
            in (json['seen']! as Map<String, Object?>).entries)
          if (value case [final int revision, final String? mark])
            key: (revision: revision, mark: mark),
      });

  Map<String, Object?> toJson() => {
    'owner': owner,
    'seen': {
      for (final MapEntry(:key, :value) in seen.entries)
        key: [value.revision, value.mark],
    },
  };
}

/// There is nothing more to do now.
final class const _Stopped({required final bool isOffline})
    implements Exception;
