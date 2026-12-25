import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// The venue's code, as staff see it. Guests never get this from the server:
/// they have to read the code in the venue.
@immutable
class const VenueCodeDto({
  required final VenueCode code,

  /// Since when guests need this code.
  required final DateTime changedAt,
}) {
  /// Decodes a [VenueCodeDto] from JSON.
  factory VenueCodeDto.fromJson(Map<String, Object?> json) => VenueCodeDto(
    code: VenueCode.fromJson(json['code']),
    changedAt:
        DateTime.tryParse(field(json, 'changedAt')) ??
        (throw ArgumentError.value(
          json['changedAt'],
          'changedAt',
          'Expected a time.',
        )),
  );

  /// Serializes this code to JSON.
  Map<String, Object?> toJson() => {
    'code': code.toJson(),
    'changedAt': changedAt.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      other is VenueCodeDto &&
      other.code == code &&
      other.changedAt.isAtSameMomentAs(changedAt);

  @override
  int get hashCode => code.hashCode;
}
