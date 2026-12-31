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
  final String? packVersion,
}) {
  /// Decodes a [CorsairConfigDto] from JSON.
  factory CorsairConfigDto.fromJson(Map<String, Object?> json) =>
      CorsairConfigDto(
        registrationMode: RegistrationMode.fromName(
          json['registrationMode']! as String,
        ),
        resourceLabel: (json['resourceLabel'] as String?) ?? 'Energy',
        packVersion: json['packVersion'] as String?,
      );

  /// Encodes this config to JSON.
  Map<String, Object?> toJson() => {
    'registrationMode': registrationMode.name,
    'resourceLabel': resourceLabel,
    if (packVersion != null) 'packVersion': packVersion,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CorsairConfigDto &&
          other.registrationMode == registrationMode &&
          other.resourceLabel == resourceLabel &&
          other.packVersion == packVersion);

  @override
  int get hashCode => Object.hash(registrationMode, resourceLabel, packVersion);
}

/// Fetches public Corsair runtime settings, such as the registration mode.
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

  /// Another text when the bot of [pack] is another one. `null` without a bot,
  /// and from a server that is older than this field.
  final String? botVersion,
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
        botVersion: _botVersionOf(json),
      );

  /// Encodes this response to JSON.
  Map<String, Object?> toJson() => {
    'pack': pack?.toJson(),
    'catalogFingerprint': ?catalogFingerprint,
    'botVersion': ?botVersion,
  };
}

String? _botVersionOf(Map<String, Object?> json) =>
    switch (json['botVersion']) {
      final String? value => value,
      final other => throw ArgumentError.value(other, 'botVersion'),
    };

/// Names the cards of the server.
@immutable
class const CardVersionResponse({
  /// [CardCatalog.fingerprint] of all cards on the server.
  required final String catalogFingerprint,

  /// See [CardPackResponse.botVersion].
  final String? botVersion,
}) {
  /// Decodes a [CardVersionResponse] from JSON.
  factory CardVersionResponse.fromJson(Map<String, Object?> json) =>
      switch (json['catalogFingerprint']) {
        final String value => CardVersionResponse(
          catalogFingerprint: value,
          botVersion: _botVersionOf(json),
        ),
        final other => throw ArgumentError.value(other, 'catalogFingerprint'),
      };

  /// Encodes this response to JSON.
  Map<String, Object?> toJson() => {
    'catalogFingerprint': catalogFingerprint,
    'botVersion': ?botVersion,
  };
}

/// Fetches the server's custom card pack. The server reads it from where the
/// owner keeps it, so that the client needs to reach only the server.
///
/// The cards are only for players. A server without a pack answers everyone.
const getCardPack = Endpoint<EmptyPayload, CardPackResponse>.get(
  '/api/v1/corsair/card-pack',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: CardPackResponse.fromJson,
  encodeResponse: _encodeCardPack,
);

/// Which cards the server plays with, without the cards themselves, which can be
/// several megabytes. Whoever may see the pack may ask.
const getCardVersion = Endpoint<EmptyPayload, CardVersionResponse>.get(
  '/api/v1/corsair/card-version',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: CardVersionResponse.fromJson,
  encodeResponse: _encodeCardVersion,
);

/// Whether the sender may see the files in the server's branding folder, such
/// as the pictures of its cards. The proxy that serves them asks this first.
const checkBrandingAccess = Endpoint<EmptyPayload, EmptyPayload>.get(
  '/api/v1/corsair/branding-access',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeCardVersion(CardVersionResponse value) =>
    value.toJson();
Map<String, Object?> _encodeCardPack(CardPackResponse value) => value.toJson();
Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();
Map<String, Object?> _encodeConfig(CorsairConfigDto value) => value.toJson();
