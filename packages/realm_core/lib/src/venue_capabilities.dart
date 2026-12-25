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
}) {
  /// Decodes a [VenueCapabilities] payload from JSON.
  factory VenueCapabilities.fromJson(Map<String, Object?> json) =>
      VenueCapabilities(
        aiAssistantEnabled: _readBoolField(json, 'aiAssistantEnabled'),
        eventsEnabled: _readBoolField(json, 'eventsEnabled'),
        onlineOrderingEnabled: _readBoolField(json, 'onlineOrderingEnabled'),
        paymentsEnabled: _readBoolField(json, 'paymentsEnabled'),
        itemOptionsEnabled: _readBoolField(json, 'itemOptionsEnabled'),
        takeawayEnabled: _readBoolField(json, 'takeawayEnabled'),
      );

  /// Serializes these capability flags to JSON.
  Map<String, Object?> toJson() => {
    'aiAssistantEnabled': aiAssistantEnabled,
    'eventsEnabled': eventsEnabled,
    'onlineOrderingEnabled': onlineOrderingEnabled,
    'paymentsEnabled': paymentsEnabled,
    'itemOptionsEnabled': itemOptionsEnabled,
    'takeawayEnabled': takeawayEnabled,
  };

  /// Returns a copy of these capabilities with the given fields updated.
  VenueCapabilities copyWith({
    bool? aiAssistantEnabled,
    bool? eventsEnabled,
    bool? onlineOrderingEnabled,
    bool? paymentsEnabled,
    bool? itemOptionsEnabled,
    bool? takeawayEnabled,
  }) => VenueCapabilities(
    aiAssistantEnabled: aiAssistantEnabled ?? this.aiAssistantEnabled,
    eventsEnabled: eventsEnabled ?? this.eventsEnabled,
    onlineOrderingEnabled: onlineOrderingEnabled ?? this.onlineOrderingEnabled,
    paymentsEnabled: paymentsEnabled ?? this.paymentsEnabled,
    itemOptionsEnabled: itemOptionsEnabled ?? this.itemOptionsEnabled,
    takeawayEnabled: takeawayEnabled ?? this.takeawayEnabled,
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
          other.takeawayEnabled == takeawayEnabled;

  @override
  int get hashCode => Object.hash(
    aiAssistantEnabled,
    eventsEnabled,
    onlineOrderingEnabled,
    paymentsEnabled,
    itemOptionsEnabled,
    takeawayEnabled,
  );

  @override
  String toString() =>
      'VenueCapabilities(aiAssistantEnabled: $aiAssistantEnabled, '
      'eventsEnabled: $eventsEnabled, '
      'onlineOrderingEnabled: $onlineOrderingEnabled, '
      'paymentsEnabled: $paymentsEnabled, '
      'itemOptionsEnabled: $itemOptionsEnabled, '
      'takeawayEnabled: $takeawayEnabled)';
}
