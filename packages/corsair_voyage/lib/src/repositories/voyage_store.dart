import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:realm_client/realm_client.dart';

/// Keeps the voyage of the player on this device.
class const VoyageStore(final AppStorage _storage) {
  static const String _name = 'voyage_run';

  /// The kept voyage, or `null` if there is none that this version can read.
  VoyageRun? load() {
    final text = _storage.read(_name);
    if (text == null) {
      return null;
    }
    try {
      return VoyageRun.fromJson(jsonDecode(text) as Map<String, Object?>);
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
}
