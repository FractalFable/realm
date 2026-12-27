import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// How new player accounts may join a Corsair server instance.
enum RegistrationMode {
  open,
  inviteOnly;

  /// Parses a [RegistrationMode] from its wire [name].
  static RegistrationMode fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(
        name,
        'registrationMode',
        'Unknown RegistrationMode.',
      ));
}

/// Public runtime configuration returned to Corsair clients on startup.
@immutable
class const CorsairConfigDto({
  required final RegistrationMode registrationMode,
  final String resourceLabel = 'Energy',
  final String? cardPackUrl,
  final String? packVersion,
}) {
  /// Decodes a [CorsairConfigDto] from JSON.
  factory CorsairConfigDto.fromJson(Map<String, Object?> json) =>
      CorsairConfigDto(
        registrationMode: RegistrationMode.fromName(
          json['registrationMode']! as String,
        ),
        resourceLabel: (json['resourceLabel'] as String?) ?? 'Energy',
        cardPackUrl: json['cardPackUrl'] as String?,
        packVersion: json['packVersion'] as String?,
      );

  /// Encodes this config to JSON.
  Map<String, Object?> toJson() => {
    'registrationMode': registrationMode.name,
    'resourceLabel': resourceLabel,
    if (cardPackUrl != null) 'cardPackUrl': cardPackUrl,
    if (packVersion != null) 'packVersion': packVersion,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CorsairConfigDto &&
          other.registrationMode == registrationMode &&
          other.resourceLabel == resourceLabel &&
          other.cardPackUrl == cardPackUrl &&
          other.packVersion == packVersion);

  @override
  int get hashCode =>
      Object.hash(registrationMode, resourceLabel, cardPackUrl, packVersion);
}

/// Fetches public Corsair runtime settings (registration mode and optional
/// operator-configured card pack manifest URL).
const getCorsairConfig = Endpoint<EmptyPayload, CorsairConfigDto>.get(
  '/api/v1/corsair/config',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: CorsairConfigDto.fromJson,
  encodeResponse: _encodeConfig,
  requiresAuth: false,
);

/// The cards that whoever runs the server adds to the built-in ones, or has in
/// their place, with rules of their own.
@immutable
class const CardPackResponse({
  required final CardPackManifest? pack,

  /// [CardCatalog.fingerprint] of all cards on the server, with the built-in
  /// ones unless the pack replaces them. `null` from a server that is older
  /// than this field.
  final String? catalogFingerprint,
}) {
  /// Decodes a [CardPackResponse] from JSON.
  factory CardPackResponse.fromJson(Map<String, Object?> json) =>
      CardPackResponse(
        pack: switch (json['pack']) {
          null => null,
          final Map<String, Object?> pack => CardPackManifest.fromJson(pack),
          final other => throw ArgumentError.value(other, 'pack'),
        },
        catalogFingerprint: switch (json['catalogFingerprint']) {
          final String? value => value,
          final other => throw ArgumentError.value(other, 'catalogFingerprint'),
        },
      );

  /// Encodes this response to JSON.
  Map<String, Object?> toJson() => {
    'pack': pack?.toJson(),
    'catalogFingerprint': ?catalogFingerprint,
  };
}

/// Fetches the server's custom card pack. The server reads it from where the
/// owner keeps it, so that the client needs to reach only the server.
const getCardPack = Endpoint<EmptyPayload, CardPackResponse>.get(
  '/api/v1/corsair/card-pack',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: CardPackResponse.fromJson,
  encodeResponse: _encodeCardPack,
  requiresAuth: false,
);

Map<String, Object?> _encodeCardPack(CardPackResponse value) => value.toJson();
Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();
Map<String, Object?> _encodeConfig(CorsairConfigDto value) => value.toJson();
