import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:realm_client/realm_client.dart';

/// Keeps the tournament against bots on this device, also the last one that is
/// over.
class const BotTournamentStore(final AppStorage _storage) {
  static const String _name = 'bot_tournament';

  /// The kept one, or `null` if there is none that this version can read.
  BotTournament? load() {
    final text = _storage.read(_name);
    if (text == null) {
      return null;
    }
    try {
      return BotTournament.fromJson(jsonDecode(text) as Map<String, Object?>);
      // Damaged, or from another version, whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  /// Keeps [run]. Returns `false` if the device has no room for it.
  bool save(BotTournament run) =>
      _storage.write(_name, jsonEncode(run.toJson()));
}
