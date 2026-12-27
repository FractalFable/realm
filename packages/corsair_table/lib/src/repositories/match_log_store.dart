import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:realm_client/realm_client.dart';

/// Keeps the private logs of the last solo and goldfish matches on this device.
///
/// Browsers have room for about 5 million characters in all, and a match takes
/// around 40,000, so the oldest ones go.
class const MatchLogStore(
  final AppStorage _storage, {
  final int maxLogs = 60,
  final int maxLength = 2000000,
}) {
  static const _index = 'match_logs';

  static String _name(String id) => 'match_log.$id';

  /// How long each log is, from the oldest to the newest.
  Map<String, int> _lengths() {
    try {
      return switch (jsonDecode(_storage.read(_index) ?? '{}')) {
        final Map<String, Object?> lengths => {...lengths.cast<String, int>()},
        _ => {},
      };
      // Damaged. The logs are of no use to a player, so nothing is said.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return {};
    }
  }

  /// The matches with a log, from the oldest to the newest.
  List<String> get ids => _lengths().keys.toList();

  /// The log called [id], or `null` if there is none that this version reads.
  MatchRecord? load(String id) {
    final text = _storage.read(_name(id));
    if (text == null) {
      return null;
    }
    try {
      return MatchRecord.fromJson(jsonDecode(text) as Map<String, Object?>);
      // Damaged, or from another version, whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  /// Every log that can be read, from the oldest to the newest.
  List<MatchRecord> loadAll() => [for (final id in ids) ?load(id)];

  /// Keeps [log] instead of what it was before, and lets old ones go for it.
  void save(MatchRecord log) {
    final text = jsonEncode(log.toJson());
    // The one that is played now counts as the newest.
    final lengths = _lengths()
      ..remove(log.id)
      ..[log.id] = text.length;
    bool isTooMuch() =>
        lengths.length > maxLogs ||
        lengths.values.fold(0, (sum, length) => sum + length) > maxLength;
    bool dropOldest() {
      final oldest = lengths.keys.first;
      if (oldest == log.id) {
        return false;
      }
      lengths.remove(oldest);
      _storage.remove(_name(oldest));
      return true;
    }

    while (isTooMuch() && dropOldest()) {}
    // The list needs room, too.
    while (!_storage.write(_name(log.id), text) ||
        !_storage.write(_index, jsonEncode(lengths))) {
      if (!dropOldest()) {
        // There is no room for even this one.
        _storage
          ..remove(_name(log.id))
          ..remove(_index);
        break;
      }
    }
  }

  /// Forgets every log, as when the player signs out.
  void forgetAll() {
    for (final id in ids) {
      _storage.remove(_name(id));
    }
    _storage.remove(_index);
  }
}
