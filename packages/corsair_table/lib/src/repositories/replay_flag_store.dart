import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:realm_client/realm_client.dart';

import '../cubit/replay_flags.dart';

/// Keeps the flags of replays on this device, for the [maxReplays] whose flags
/// were changed last.
class const ReplayFlagStore(
  final AppStorage _storage, {
  final int maxReplays = 100,
}) {
  static const _name = 'replay_flags';

  /// The flags of [record]. None if there are none that this version can read.
  ReplayFlags load(ReplayRecord record) {
    final flags = loadAll()[replayChecksum(record)] ?? ReplayFlags.none;
    return ReplayFlags(
      flags.all.where(
        (flag) => flag.step >= 0 && flag.step <= record.actions.length,
      ),
    );
  }

  /// Keeps [flags] for [record] instead of those before. Returns `false` if the
  /// device has no room for them.
  bool save(ReplayRecord record, ReplayFlags flags) {
    final id = replayChecksum(record);
    return _write({...loadAll()..remove(id), id: flags});
  }

  /// All flags by the [replayChecksum] of their replay, from the oldest to the
  /// newest.
  Map<String, ReplayFlags> loadAll() {
    try {
      return replayFlagsFromJson(jsonDecode(_storage.read(_name) ?? '{}'));
      // Damaged, whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return {};
    }
  }

  /// Adds those of [others] whose replays have no flags here, for as long as
  /// there is room. They count as older than the ones here.
  ({int added, int noRoom}) restore(Map<String, ReplayFlags> others) {
    final here = loadAll();
    final missing = [
      for (final other in others.entries)
        if (!here.containsKey(other.key) && other.value.all.isNotEmpty) other,
    ];
    final room = maxReplays - here.length;
    final added = missing
        .skip(missing.length > room ? missing.length - room : 0)
        .toList();
    if (added.isNotEmpty && !_write({...Map.fromEntries(added), ...here})) {
      added.clear();
    }
    return (added: added.length, noRoom: missing.length - added.length);
  }

  bool _write(Map<String, ReplayFlags> all) {
    final kept = {
      for (final MapEntry(:key, :value) in all.entries)
        if (value.all.isNotEmpty) key: value,
    };
    if (kept.isEmpty) {
      _storage.remove(_name);
      return true;
    }
    final newest = kept.entries.skip(
      kept.length > maxReplays ? kept.length - maxReplays : 0,
    );
    return _storage.write(
      _name,
      jsonEncode(replayFlagsToJson(Map.fromEntries(newest))),
    );
  }

  /// Forgets all flags, as when the player signs out.
  void forgetAll() => _storage.remove(_name);
}

/// Encodes what [ReplayFlagStore.loadAll] gives.
Map<String, Object?> replayFlagsToJson(Map<String, ReplayFlags> all) => {
  for (final MapEntry(:key, :value) in all.entries)
    key: [for (final flag in value.all) flag.toJson()],
};

/// Decodes what [replayFlagsToJson] wrote. A replay whose flags are damaged
/// does not take the others along. Throws if [json] is something else.
Map<String, ReplayFlags> replayFlagsFromJson(Object? json) {
  ReplayFlags? read(Object? flags) {
    try {
      return ReplayFlags([
        for (final flag in flags! as List<Object?>)
          ReplayFlag.fromJson(flag! as Map<String, Object?>),
      ]);
      // Whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  return {
    for (final MapEntry(:key, :value)
        in (json! as Map<String, Object?>).entries)
      key: ?read(value),
  };
}
