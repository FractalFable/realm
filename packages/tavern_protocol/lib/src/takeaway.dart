import 'package:meta/meta.dart';

import 'json_fields.dart';

/// Whether guests can order without a table now, and if not, why.
@immutable
class const TakeawayDto({
  /// Whether the venue is open by its own clock. Also `true` if it has said
  /// nothing about its hours.
  required final bool isVenueOpen,

  /// Whether staff have paused takeaway, such as on a busy night.
  required final bool isPaused,
}) {
  /// Decodes a [TakeawayDto] from JSON.
  factory TakeawayDto.fromJson(Map<String, Object?> json) => TakeawayDto(
    isVenueOpen: field(json, 'isVenueOpen'),
    isPaused: field(json, 'isPaused'),
  );

  /// Whether an order would be taken.
  bool get canOrder => isVenueOpen && !isPaused;

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {
    'isVenueOpen': isVenueOpen,
    'isPaused': isPaused,
  };

  @override
  bool operator ==(Object other) =>
      other is TakeawayDto &&
      other.isVenueOpen == isVenueOpen &&
      other.isPaused == isPaused;

  @override
  int get hashCode => Object.hash(isVenueOpen, isPaused);

  @override
  String toString() => 'TakeawayDto(${toJson()})';
}

/// Asks to pause takeaway, or to take orders again.
@immutable
class const PauseTakeawayRequest({required final bool isPaused}) {
  /// Decodes a [PauseTakeawayRequest] from JSON.
  factory PauseTakeawayRequest.fromJson(Map<String, Object?> json) =>
      PauseTakeawayRequest(isPaused: field(json, 'isPaused'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'isPaused': isPaused};
}
