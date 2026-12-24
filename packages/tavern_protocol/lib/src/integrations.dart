import 'package:meta/meta.dart';
import 'package:realm_core/realm_core.dart';

import 'json_fields.dart';

/// An outside service, and whether the venue has a key for it. Never has the key.
@immutable
class const IntegrationDto({
  required final IntegrationKeyStatus status,

  /// Whether the server can no longer decrypt the saved key, so that an admin
  /// has to enter it again.
  final bool isUnreadable = false,
}) {
  /// Decodes an [IntegrationDto] from JSON.
  factory IntegrationDto.fromJson(Map<String, Object?> json) => IntegrationDto(
    status: IntegrationKeyStatus.fromJson(field(json, 'status')),
    isUnreadable: field(json, 'isUnreadable'),
  );

  /// Serializes this integration to JSON.
  Map<String, Object?> toJson() => {
    'status': status.toJson(),
    'isUnreadable': isUnreadable,
  };

  @override
  bool operator ==(Object other) =>
      other is IntegrationDto &&
      other.status == status &&
      other.isUnreadable == isUnreadable;

  @override
  int get hashCode => Object.hash(status, isUnreadable);

  @override
  String toString() => 'IntegrationDto($status, isUnreadable: $isUnreadable)';
}

/// Every outside service that can have a key.
@immutable
class IntegrationListDto({
  required List<IntegrationDto> integrations,

  /// Whether the server has a master key. Without one it cannot save any keys.
  required final bool canSave,
}) {
  /// Decodes an [IntegrationListDto] from JSON.
  factory IntegrationListDto.fromJson(Map<String, Object?> json) =>
      IntegrationListDto(
        integrations: listField(json, 'integrations', IntegrationDto.fromJson),
        canSave: field(json, 'canSave'),
      );

  /// One for each provider.
  final List<IntegrationDto> integrations = List.unmodifiable(integrations);

  /// Serializes this list to JSON.
  Map<String, Object?> toJson() => {
    'integrations': [for (final entry in integrations) entry.toJson()],
    'canSave': canSave,
  };

  @override
  bool operator ==(Object other) =>
      other is IntegrationListDto &&
      other.canSave == canSave &&
      listEquals(other.integrations, integrations);

  @override
  int get hashCode => Object.hash(canSave, Object.hashAll(integrations));
}

/// Saves the key for a provider, and replaces the one before.
@immutable
class const SaveIntegrationKeyRequest({
  required final IntegrationProvider provider,

  /// The key as the admin pasted it.
  required final String key,
}) {
  /// Decodes a [SaveIntegrationKeyRequest] from JSON.
  factory SaveIntegrationKeyRequest.fromJson(Map<String, Object?> json) =>
      SaveIntegrationKeyRequest(
        provider: _provider(json),
        key: switch (json['key']) {
          final String key => key,
          // Without the value, which could be the secret in a wrong shape.
          _ => throw ArgumentError('Expected String.', 'key'),
        },
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'provider': provider.name, 'key': key};

  /// Without the key, which must not end up in a log.
  @override
  String toString() => 'SaveIntegrationKeyRequest(${provider.name})';
}

/// Names one provider.
@immutable
class const IntegrationRequest(final IntegrationProvider provider) {
  /// Decodes an [IntegrationRequest] from JSON.
  factory IntegrationRequest.fromJson(Map<String, Object?> json) =>
      IntegrationRequest(_provider(json));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'provider': provider.name};
}

IntegrationProvider _provider(Map<String, Object?> json) =>
    .fromName(field(json, 'provider'));
