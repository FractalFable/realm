import 'package:realm_protocol/realm_protocol.dart';

import 'takeaway.dart';

/// `GET /api/v1/takeaway`: whether guests can order without a table now. For
/// everyone. This and the one below exist only if the venue offers takeaway.
const getTakeaway = Endpoint<EmptyPayload, TakeawayDto>.get(
  '/api/v1/takeaway',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: TakeawayDto.fromJson,
  encodeResponse: _encodeTakeaway,
  requiresAuth: false,
);

/// `POST /api/v1/takeaway/pause`: stops new orders without a table, or takes
/// them again. For everyone who is signed in. Orders that are there stay.
const pauseTakeaway = Endpoint<PauseTakeawayRequest, TakeawayDto>.post(
  '/api/v1/takeaway/pause',
  decodeRequest: PauseTakeawayRequest.fromJson,
  encodeRequest: _encodePause,
  decodeResponse: TakeawayDto.fromJson,
  encodeResponse: _encodeTakeaway,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodePause(PauseTakeawayRequest value) => value.toJson();

Map<String, Object?> _encodeTakeaway(TakeawayDto value) => value.toJson();
