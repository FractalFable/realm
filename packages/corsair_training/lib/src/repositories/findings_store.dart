// realm-allow-unused-file: the page with the weak spots uses it, in the next PR.

import 'dart:convert';

import 'package:realm_client/realm_client.dart';

import '../findings/weak_spots.dart';

/// Keeps what the bot found in the matches on this device, because looking for
/// it takes a few seconds for each. A newer bot does not look again.
class const FindingsStore(final AppStorage _storage) {
  static const _name = 'match_findings';

  /// By the id of the match, without what this version cannot read.
  Map<String, MatchFindings> load() {
    final all = _read(
      () => (jsonDecode(_storage.read(_name) ?? '{}') as Map)
          .cast<String, Object?>(),
    );
    return {
      for (final MapEntry(:key, :value) in (all ?? const {}).entries)
        key: ?_read(() => MatchFindings.fromJson((value! as Map).cast())),
    };
  }

  /// `null` if it is damaged, or from another version. It can be found again.
  static T? _read<T extends Object>(T Function() read) {
    try {
      return read();
      // Reading it can fail in any way.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  /// Keeps [all] instead of what was there, if there is room.
  void save(Map<String, MatchFindings> all) => _storage.write(
    _name,
    jsonEncode({
      for (final MapEntry(:key, :value) in all.entries) key: value.toJson(),
    }),
  );

  /// Notes that the player has found something as good as the bot at [moment].
  void solve(Moment moment) {
    final all = load();
    final id = moment.match.id;
    if (all[id] case final found?
        when !found.solved.contains(moment.move.step)) {
      save({
        ...all,
        id: MatchFindings(
          decisions: found.decisions,
          moves: found.moves,
          solved: {...found.solved, moment.move.step},
        ),
      });
    }
  }

  /// Forgets everything, as when the player signs out.
  void forgetAll() => _storage.remove(_name);
}
