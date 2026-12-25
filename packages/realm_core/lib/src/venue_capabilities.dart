import 'package:meta/meta.dart';

bool _readBoolField(Map<String, Object?> json, String key) =>
    switch (json[key]) {
      null => false,
      final bool value => value,
      final other => throw ArgumentError.value(
        other,
        key,
        'Expected a boolean value.',
      ),
    };

/// Non-secret feature flags derived server-side from configured BYOK keys and
/// enabled integrations.
@immutable
class const VenueCapabilities({
  final bool aiAssistantEnabled = false,
  final bool eventsEnabled = false,
  final bool onlineOrderingEnabled = false,
  final bool paymentsEnabled = false,

  /// Whether items can have choices and paid extras.
  final bool itemOptionsEnabled = false,

  /// Whether guests can order without a table, and collect the order. Only
  /// together with [onlineOrderingEnabled].
  final bool takeawayEnabled = false,

  /// Whether guests at a table can ask the staff to play a song.
  final bool songRequestsEnabled = false,

  /// Whether guests can ask the staff to keep a table free.
  final bool reservationsEnabled = false,

  /// Whether guests at a table need the code that they can read in the venue to
  /// order, and to ask for songs. Only together with [onlineOrderingEnabled] or
  /// [songRequestsEnabled].
  final bool venueCodeEnabled = false,

  /// Whether staff can see the weather forecast for the venue.
  final bool weatherEnabled = false,

  /// Whether staff can host a quiz that tables play on their phones.
  final bool triviaEnabled = false,
}) {
  /// Decodes a [VenueCapabilities] payload from JSON.
  factory VenueCapabilities.fromJson(Map<String, Object?> json) =>
      VenueCapabilities(
        aiAssistantEnabled: _readBoolField(json, 'aiAssistantEnabled'),
        eventsEnabled: _readBoolField(json, 'eventsEnabled'),
        onlineOrderingEnabled: _readBoolField(json, 'onlineOrderingEnabled'),
        paymentsEnabled: _readBoolField(json, 'paymentsEnabled'),
        itemOptionsEnabled: _readBoolField(json, 'itemOptionsEnabled'),
        songRequestsEnabled: _readBoolField(json, 'songRequestsEnabled'),
        reservationsEnabled: _readBoolField(json, 'reservationsEnabled'),
        takeawayEnabled: _readBoolField(json, 'takeawayEnabled'),
        venueCodeEnabled: _readBoolField(json, 'venueCodeEnabled'),
        weatherEnabled: _readBoolField(json, 'weatherEnabled'),
        triviaEnabled: _readBoolField(json, 'triviaEnabled'),
      );

  /// Serializes these capability flags to JSON.
  Map<String, Object?> toJson() => {
    'aiAssistantEnabled': aiAssistantEnabled,
    'eventsEnabled': eventsEnabled,
    'onlineOrderingEnabled': onlineOrderingEnabled,
    'paymentsEnabled': paymentsEnabled,
    'itemOptionsEnabled': itemOptionsEnabled,
    'takeawayEnabled': takeawayEnabled,
    'songRequestsEnabled': songRequestsEnabled,
    'reservationsEnabled': reservationsEnabled,
    'venueCodeEnabled': venueCodeEnabled,
    'weatherEnabled': weatherEnabled,
    'triviaEnabled': triviaEnabled,
  };

  /// Returns a copy of these capabilities with the given fields updated.
  VenueCapabilities copyWith({
    bool? aiAssistantEnabled,
    bool? eventsEnabled,
    bool? onlineOrderingEnabled,
    bool? paymentsEnabled,
    bool? itemOptionsEnabled,
    bool? takeawayEnabled,
    bool? songRequestsEnabled,
    bool? reservationsEnabled,
    bool? venueCodeEnabled,
    bool? weatherEnabled,
    bool? triviaEnabled,
  }) => VenueCapabilities(
    aiAssistantEnabled: aiAssistantEnabled ?? this.aiAssistantEnabled,
    eventsEnabled: eventsEnabled ?? this.eventsEnabled,
    onlineOrderingEnabled: onlineOrderingEnabled ?? this.onlineOrderingEnabled,
    paymentsEnabled: paymentsEnabled ?? this.paymentsEnabled,
    itemOptionsEnabled: itemOptionsEnabled ?? this.itemOptionsEnabled,
    songRequestsEnabled: songRequestsEnabled ?? this.songRequestsEnabled,
    reservationsEnabled: reservationsEnabled ?? this.reservationsEnabled,
    takeawayEnabled: takeawayEnabled ?? this.takeawayEnabled,
    venueCodeEnabled: venueCodeEnabled ?? this.venueCodeEnabled,
    weatherEnabled: weatherEnabled ?? this.weatherEnabled,
    triviaEnabled: triviaEnabled ?? this.triviaEnabled,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VenueCapabilities &&
          other.aiAssistantEnabled == aiAssistantEnabled &&
          other.eventsEnabled == eventsEnabled &&
          other.onlineOrderingEnabled == onlineOrderingEnabled &&
          other.paymentsEnabled == paymentsEnabled &&
          other.itemOptionsEnabled == itemOptionsEnabled &&
          other.takeawayEnabled == takeawayEnabled &&
          other.songRequestsEnabled == songRequestsEnabled &&
          other.reservationsEnabled == reservationsEnabled &&
          other.venueCodeEnabled == venueCodeEnabled &&
          other.weatherEnabled == weatherEnabled &&
          other.triviaEnabled == triviaEnabled;

  @override
  int get hashCode => Object.hash(
    aiAssistantEnabled,
    eventsEnabled,
    onlineOrderingEnabled,
    paymentsEnabled,
    itemOptionsEnabled,
    takeawayEnabled,
    songRequestsEnabled,
    reservationsEnabled,
    venueCodeEnabled,
    weatherEnabled,
    triviaEnabled,
  );

  @override
  String toString() =>
      'VenueCapabilities(aiAssistantEnabled: $aiAssistantEnabled, '
      'eventsEnabled: $eventsEnabled, '
      'onlineOrderingEnabled: $onlineOrderingEnabled, '
      'paymentsEnabled: $paymentsEnabled, '
      'itemOptionsEnabled: $itemOptionsEnabled, '
      'takeawayEnabled: $takeawayEnabled, '
      'songRequestsEnabled: $songRequestsEnabled, '
      'reservationsEnabled: $reservationsEnabled, '
      'venueCodeEnabled: $venueCodeEnabled, '
      'weatherEnabled: $weatherEnabled, '
      'triviaEnabled: $triviaEnabled)';
}
