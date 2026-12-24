import 'package:meta/meta.dart';

import 'json_fields.dart';

/// What a browser needs before it can get notifications from this server.
@immutable
class const PushKeyDto(
  /// The server's public key in Base64url, or `null` if this server cannot send
  /// notifications.
  final String? publicKey,
) {
  /// Decodes a [PushKeyDto] from JSON.
  factory PushKeyDto.fromJson(Map<String, Object?> json) =>
      PushKeyDto(field(json, 'publicKey'));

  /// Serializes this key to JSON.
  Map<String, Object?> toJson() => {'publicKey': publicKey};

  @override
  bool operator ==(Object other) =>
      other is PushKeyDto && other.publicKey == publicKey;

  @override
  int get hashCode => publicKey.hashCode;
}

/// Where a browser gets its notifications, as its Push API says it.
@immutable
class const PushSubscriptionDto({
  /// An address at the push service of the browser's maker.
  required final String endpoint,

  /// The browser's public key in Base64url.
  required final String p256dh,

  /// The secret that the server and the browser share, in Base64url.
  required final String auth,
}) {
  /// Decodes a [PushSubscriptionDto] from JSON.
  factory PushSubscriptionDto.fromJson(Map<String, Object?> json) =>
      PushSubscriptionDto(
        endpoint: field(json, 'endpoint'),
        p256dh: field(json, 'p256dh'),
        auth: field(json, 'auth'),
      );

  /// Serializes this subscription to JSON.
  Map<String, Object?> toJson() => {
    'endpoint': endpoint,
    'p256dh': p256dh,
    'auth': auth,
  };

  @override
  bool operator ==(Object other) =>
      other is PushSubscriptionDto &&
      other.endpoint == endpoint &&
      other.p256dh == p256dh &&
      other.auth == auth;

  @override
  int get hashCode => Object.hash(endpoint, p256dh, auth);
}
