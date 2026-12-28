import 'dart:convert';
import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:realm_client/realm_client.dart';

/// Keeps the private logs of the last solo and goldfish matches on this device.
///
/// Browsers have room for about 5 million characters in all, and a match takes
/// around 40,000, so the oldest ones go. What is left of them are their
/// [results], which take around 200 each.
class const MatchLogStore(
  final AppStorage _storage, {
  final int maxLogs = 60,
  final int maxLength = 2000000,
}) {
  static const _index = 'match_logs';
  static const _results = 'match_results';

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

  /// How the finished matches against the bot ended, from the oldest to the
  /// newest, also of those whose log is gone.
  List<PlayedResult> results() {
    try {
      if (_storage.read(_results) case final text?) {
        return [
          for (final json in jsonDecode(text) as List<Object?>)
            PlayedResult.fromJson(json! as Map<String, Object?>),
        ];
      }
      // Damaged, or from another version. The logs still know the last ones.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      _storage.remove(_results);
    }
    return [for (final log in loadAll()) ?PlayedResult.of(log)];
  }

  /// What to keep as [results] with [log], or `null` if that is there already.
  /// The first time, this has those of the logs from before there were results,
  /// which are about to go.
  String? _resultsWith(MatchRecord log) {
    final result = PlayedResult.of(log);
    final isFirst = _storage.read(_results) == null;
    if (result == null && !isFirst) {
      return null;
    }
    final kept = results();
    if (!isFirst && kept.any((other) => other.id == log.id)) {
      return null;
    }
    final all = [
      for (final other in kept)
        if (other.id != log.id) other,
      ?result,
    ];
    return jsonEncode(
      all.skip(max(0, all.length - PlayedResult.maxCount)).toList(),
    );
  }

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

    if (_resultsWith(log) case final results?) {
      while (!_storage.write(_results, results) && dropOldest()) {}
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

  /// Forgets every log and result, as when the player signs out.
  void forgetAll() {
    for (final id in ids) {
      _storage.remove(_name(id));
    }
    _storage
      ..remove(_index)
      ..remove(_results);
  }
}
