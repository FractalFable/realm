import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// What is in the file of a backup.
@immutable
class const BackupFile({
  /// When it was made.
  required final DateTime savedAt,

  /// The JSON of each part, by its name.
  required final Map<String, Object> parts,
}) {
  /// Reads what [encode] wrote. An error is a sentence for the player.
  static Result<BackupFile, String> decode(String? text) {
    const notOne = Err<BackupFile, String>(
      'This file is not a backup, or it is damaged.',
    );
    if (text == null) {
      return notOne;
    }
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return notOne;
    }
    if (json case {'format': _format, 'version': final int version}) {
      if (version > _version) {
        return const Err(
          'This backup is from a newer version of the app. Update this one '
          'first.',
        );
      }
      if (json case {
        'savedAt': final String savedAt,
        'parts': final Map<String, Object?> parts,
      }) {
        if (DateTime.tryParse(savedAt) case final time?) {
          return Ok(
            BackupFile(
              savedAt: time,
              parts: {
                for (final MapEntry(:key, :value) in parts.entries) key: ?value,
              },
            ),
          );
        }
      }
    }
    return notOne;
  }

  static const _format = 'corsair.backup';
  static const _version = 1;

  /// How the names of all these files begin.
  static const String nameStart = 'corsair-backup-';

  /// How the names of all these files end.
  static const String nameEnd = '.json';

  /// What to call the file. Sorts by time, so two never share a name: with
  /// `(1)` at its end, the newer one would come after the older one.
  String get name {
    final DateTime(:year, :month, :day, :hour, :minute, :second) = savedAt
        .toLocal();
    String two(int number) => '$number'.padLeft(2, '0');
    return '$nameStart$year-${two(month)}-${two(day)}-'
        '${two(hour)}${two(minute)}${two(second)}$nameEnd';
  }

  /// The text of the file.
  String encode() => jsonEncode({
    'format': _format,
    'version': _version,
    'savedAt': savedAt.toUtc().toIso8601String(),
    'parts': parts,
  });
}
