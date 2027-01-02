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

  /// Another number each time that the log called [id] changes, which only ever
  /// grows, and `null` without one.
  int? lengthOf(String id) => _lengths()[id];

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
  List<PlayedResult> results() =>
      _keptResults() ?? [for (final log in loadAll()) ?PlayedResult.of(log)];

  /// `null` if there are none yet, or none that this version can read. The logs
  /// still know the last ones then.
  List<PlayedResult>? _keptResults() {
    try {
      return switch (_storage.read(_results)) {
        final text? => [
          for (final json in jsonDecode(text) as List<Object?>)
            PlayedResult.fromJson(json! as Map<String, Object?>),
        ],
        null => null,
      };
      // Whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  /// What to keep as [results] with [log], or `null` if that is there already.
  /// Without any, this has those of the logs, which can be about to go.
  String? _resultsWith(MatchRecord log) {
    final result = PlayedResult.of(log);
    final kept = _keptResults();
    if (kept != null &&
        (result == null || kept.any((other) => other.id == log.id))) {
      return null;
    }
    final all = [
      for (final other in kept ?? results())
        if (other.id != log.id) other,
      ?result,
    ];
    return jsonEncode(
      all.skip(max(0, all.length - PlayedResult.maxCount)).toList(),
    );
  }

  /// All [results] take about as much room as this many logs. Letting more go
  /// for them would not help.
  static const _maxDroppedForResults = 5;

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
      for (
        var dropped = 0;
        !_storage.write(_results, results) &&
            dropped < _maxDroppedForResults &&
            dropOldest();
        dropped++
      ) {}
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

  /// Adds those of [logs] that are not here, the newest first, for as long as
  /// there is room. Unlike [save], it lets nothing go for them, also no log that
  /// this version cannot read, and leaves the [results] to [restoreResults].
  ({int added, int known, int noRoom}) restore(Iterable<MatchRecord> logs) {
    final lengths = _lengths();
    final began = {for (final id in lengths.keys) id: load(id)?.startedAt};
    final added = <String>[];
    var known = 0;
    var noRoom = 0;
    var total = lengths.values.fold(0, (sum, length) => sum + length);
    for (final log in [
      ...logs,
    ]..sort((a, b) => b.startedAt.compareTo(a.startedAt))) {
      if (_storage.read(_name(log.id)) != null) {
        known++;
        continue;
      }
      final text = jsonEncode(log.toJson());
      final next = total - (lengths[log.id] ?? 0) + text.length;
      final isOneMore = !lengths.containsKey(log.id);
      if (lengths.length + (isOneMore ? 1 : 0) > maxLogs ||
          next > maxLength ||
          !_storage.write(_name(log.id), text)) {
        noRoom++;
        continue;
      }
      total = next;
      lengths[log.id] = text.length;
      began[log.id] = log.startedAt;
      added.add(log.id);
    }
    final ids = [...lengths.keys]
      ..sort((a, b) => (began[a] ?? 0).compareTo(began[b] ?? 0));
    final index = jsonEncode({for (final id in ids) id: lengths[id]});
    // The list needs room, too.
    if (added.isNotEmpty && !_storage.write(_index, index)) {
      for (final id in added) {
        _storage.remove(_name(id));
      }
      noRoom += added.length;
      added.clear();
    }
    return (added: added.length, known: known, noRoom: noRoom);
  }

  /// Adds those of [others] that are not among the [results], the newest first,
  /// for as long as there is room. Unlike [save], it lets nothing go for them,
  /// and adds none to a list that this version cannot read.
  ({int added, int leftOut}) restoreResults(Iterable<PlayedResult> others) {
    final canRead = _keptResults() != null || _storage.read(_results) == null;
    final here = results();
    final known = {for (final result in here) result.id};
    final missing = [
      for (final other in others)
        if (known.add(other.id)) other,
    ]..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    final added = missing
        .take(canRead ? max(0, PlayedResult.maxCount - here.length) : 0)
        .toList();
    final all = [...here, ...added]
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    if (added.isNotEmpty && !_storage.write(_results, jsonEncode(all))) {
      added.clear();
    }
    return (added: added.length, leftOut: missing.length - added.length);
  }

  /// Keeps [log], which is from another device, and lets those that began before it
  /// go for it. Returns `false`, and leaves it out, if it is older than all that
  /// there is room for. The [results] stay as they are.
  bool take(MatchRecord log) {
    final text = jsonEncode(log.toJson());
    final lengths = {..._lengths(), log.id: text.length};
    // An ID begins with the time.
    int began(String id) =>
        id == log.id ? log.startedAt : int.tryParse(id.split('-').first) ?? 0;
    final ids = [...lengths.keys]..sort((a, b) => began(a) - began(b));
    bool isTooMuch() =>
        ids.length > maxLogs ||
        ids.fold(0, (sum, id) => sum + lengths[id]!) > maxLength;
    final dropped = <String>[];
    bool dropOldest() {
      if (ids.first == log.id) return false;
      dropped.add(ids.removeAt(0));
      return true;
    }

    while (isTooMuch()) {
      if (!dropOldest()) return false;
    }
    while (true) {
      for (final id in dropped) {
        _storage.remove(_name(id));
      }
      final index = jsonEncode({for (final id in ids) id: lengths[id]});
      if (_storage.write(_name(log.id), text) &&
          _storage.write(_index, index)) {
        return true;
      }
      if (!dropOldest()) {
        _storage
          ..remove(_name(log.id))
          ..write(
            _index,
            jsonEncode({
              for (final id in ids)
                if (id != log.id) id: lengths[id],
            }),
          );
        return false;
      }
    }
  }

  /// Forgets the log called [id].
  void remove(String id) {
    final lengths = _lengths()..remove(id);
    _storage
      ..remove(_name(id))
      ..write(_index, jsonEncode(lengths));
  }

  /// The log of the match that has come as far as [record], or `null` if there
  /// is none. The same match can have been started more than once.
  MatchRecord? logOf(ReplayRecord record) {
    for (final id in ids.reversed) {
      final log = id.endsWith('-${record.matchId}') ? load(id) : null;
      if (log != null &&
          log.record.seed == record.seed &&
          log.record.actions.length == record.actions.length) {
        return log;
      }
    }
    return null;
  }

  /// Whether the match with the log [id] was played to its end here. Of one
  /// against the bot, this is known also when the log is gone.
  bool hasEnded(String id) =>
      load(id)?.result != null || results().any((result) => result.id == id);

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
