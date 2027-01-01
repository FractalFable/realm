import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';
import 'package:realm_client/realm_client.dart';

import '../cubit/table_state.dart';

/// A match on this device that is still going on, as its first deal and every
/// action since.
@immutable
class const SavedLocalMatch({
  /// One that [TableMode.isLocal].
  required final TableMode mode,

  /// How well the bot plays, if there is one.
  required final BotDifficulty difficulty,

  /// What the bot likes.
  required final BotStyle style,

  /// What the player is called.
  required final String p1Handle,

  /// What the opponent is called.
  required final String p2Handle,

  /// The match so far.
  required final ReplayRecord record,
}) {
  /// Decodes what [toJson] wrote.
  factory SavedLocalMatch.fromJson(Map<String, Object?> json) =>
      SavedLocalMatch(
        mode: switch (json['mode']) {
          'soloBot' => .soloBot,
          'goldfish' => .goldfish,
          'bothSides' => .bothSides,
          final other => throw FormatException('Not a local match: $other'),
        },
        difficulty: BotDifficulty.fromName(json['difficulty']! as String),
        // Older matches have none.
        style: switch (json['style']) {
          final String name => BotStyle.fromName(name),
          _ => .balanced,
        },
        p1Handle: json['p1Handle']! as String,
        p2Handle: json['p2Handle']! as String,
        record: ReplayRecord.fromJson(json['record']! as Map<String, Object?>),
      );

  /// Encodes this match to JSON.
  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'difficulty': difficulty.name,
    if (style != .balanced) 'style': style.name,
    'p1Handle': p1Handle,
    'p2Handle': p2Handle,
    'record': record.toJson(),
  };
}

/// Keeps the last unfinished match of each local mode on this device.
///
/// A mode with matches of its own, such as a run of several fights, gives a
/// [slot], so that they and the normal ones don't replace each other.
class const LocalMatchStore(final AppStorage _storage, {final String? slot}) {
  String _name(TableMode mode) => slot == null
      ? 'local_match.${mode.name}'
      : 'local_match.$slot.${mode.name}';

  /// The match that was kept for [mode], or `null` if there is none that this
  /// version can read.
  SavedLocalMatch? load(TableMode mode) {
    final text = _storage.read(_name(mode));
    if (text == null) {
      return null;
    }
    try {
      return SavedLocalMatch.fromJson(jsonDecode(text) as Map<String, Object?>);
      // Damaged, or from another version, whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  /// Whether something is kept for [mode], also if this version cannot read it.
  bool has(TableMode mode) => _storage.read(_name(mode)) != null;

  /// Keeps [match] instead of the last one of its mode. Returns `false` if the
  /// device has no room.
  bool save(SavedLocalMatch match) =>
      _storage.write(_name(match.mode), jsonEncode(match.toJson()));

  /// Forgets the match of [mode] with [matchId]. One that another tab has
  /// started since stays.
  void forget(TableMode mode, String matchId) {
    if (load(mode)?.record.matchId == matchId) {
      _storage.remove(_name(mode));
    }
  }

  /// Forgets every match of this [slot], as when the player signs out. An app
  /// that uses other slots has to do it for each of them.
  void forgetAll() => TableMode.values.map(_name).forEach(_storage.remove);
}
