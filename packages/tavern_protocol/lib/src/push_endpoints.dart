import 'package:realm_protocol/realm_protocol.dart';

import 'push.dart';

/// `GET /api/v1/push/key`: the key that a browser needs to subscribe. This and
/// all below are for everyone who is signed in.
const getPushKey = Endpoint<EmptyPayload, PushKeyDto>.get(
  '/api/v1/push/key',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: PushKeyDto.fromJson,
  encodeResponse: _encodeKey,
);

/// `POST /api/v1/push/subscribe`: sends new orders and calls to this browser
/// until the person signs out, or 12 hours after they signed in. It goes on
/// when they are only signed out for not using the app. Call it again after
/// every sign-in.
const subscribeToPush = Endpoint<PushSubscriptionDto, EmptyPayload>.post(
  '/api/v1/push/subscribe',
  decodeRequest: PushSubscriptionDto.fromJson,
  encodeRequest: _encodeSubscription,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/push/unsubscribe`: sends nothing more to this browser.
const unsubscribeFromPush = Endpoint<EmptyPayload, EmptyPayload>.post(
  '/api/v1/push/unsubscribe',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeKey(PushKeyDto value) => value.toJson();

Map<String, Object?> _encodeSubscription(PushSubscriptionDto value) =>
    value.toJson();
