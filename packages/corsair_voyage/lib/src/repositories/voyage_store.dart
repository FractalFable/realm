import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:realm_client/realm_client.dart';

/// Keeps the voyage of the player on this device.
class const VoyageStore(final AppStorage _storage) {
  static const String _name = 'voyage_run';
  static const String _progressName = 'voyage_progress';

  /// The kept voyage, or `null` if there is none that this version can read.
  VoyageRun? load() => _read(_name, VoyageRun.fromJson);

  T? _read<T>(String name, T Function(Map<String, Object?> json) from) {
    final text = _storage.read(name);
    if (text == null) {
      return null;
    }
    try {
      return from(jsonDecode(text) as Map<String, Object?>);
      // Damaged, or from another version, whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  /// Keeps [run]. Returns `false` if the device has no room for it.
  bool save(VoyageRun run) => _storage.write(_name, jsonEncode(run.toJson()));

  /// Forgets the kept voyage.
  void clear() => _storage.remove(_name);

  /// What the player has reached so far.
  VoyageProgress loadProgress() =>
      _read(_progressName, VoyageProgress.fromJson) ?? VoyageProgress();

  /// Keeps [progress]. Returns `false` if the device has no room for it.
  bool saveProgress(VoyageProgress progress) =>
      _storage.write(_progressName, jsonEncode(progress.toJson()));
}
