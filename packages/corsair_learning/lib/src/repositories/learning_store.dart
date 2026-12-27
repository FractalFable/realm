import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:realm_client/realm_client.dart';

/// Keeps how far the player is on this device.
///
/// Each card pack with paths of its own, [packId], has progress of its own.
class const LearningStore(final AppStorage _storage, {final String? packId}) {
  String get _name =>
      packId == null ? 'learning_progress' : 'learning_progress.$packId';

  /// What was kept, or a fresh start if there is nothing that this version can
  /// read.
  LearningProgress load() {
    final text = _storage.read(_name);
    if (text == null) {
      return LearningProgress();
    }
    try {
      return LearningProgress.fromJson(
        jsonDecode(text) as Map<String, Object?>,
      );
      // Damaged, or from another version, whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return LearningProgress();
    }
  }

  /// Keeps [progress]. Returns `false` if the device has no room for it.
  bool save(LearningProgress progress) =>
      _storage.write(_name, jsonEncode(progress.toJson()));

  /// Counts the end of match [name] while its paths are not on the screen.
  void addResult(String name, {required bool won}) =>
      save(load().withResult(name, won: won));
}
