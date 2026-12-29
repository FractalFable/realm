import 'dart:convert';
import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:realm_client/realm_client.dart';

/// Keeps the run of the player and their best result on this device.
class const ArenaStore(final AppStorage _storage) {
  static const String _name = 'arena_run';
  static const String _bestName = 'arena_best';

  /// The kept run, or `null` if there is none that this version can read.
  ArenaRun? load() {
    final text = _storage.read(_name);
    if (text == null) {
      return null;
    }
    try {
      return ArenaRun.fromJson(jsonDecode(text) as Map<String, Object?>);
      // Damaged, or from another version, whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  /// Keeps [run]. Returns `false` if the device has no room for it.
  bool save(ArenaRun run) => _storage.write(_name, jsonEncode(run.toJson()));

  /// Forgets the kept run.
  void clear() => _storage.remove(_name);

  /// The most matches won in one run, or `null` if no run has a result yet.
  int? loadBest() =>
      int.tryParse(_storage.read(_bestName) ?? '')?.clamp(0, maxArenaWins);

  /// Keeps [wins] if no run was better. Returns `false` if the device has no
  /// room for it.
  bool saveBest(int wins) {
    final best = loadBest();
    return best != null && best >= wins ||
        _storage.write(_bestName, '${max(wins, 0)}');
  }
}
