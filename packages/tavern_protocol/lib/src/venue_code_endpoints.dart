import 'package:realm_protocol/realm_protocol.dart';

import 'venue_code.dart';

/// `GET /api/v1/venue-code`: the code that guests need to order at a table.
/// This and the one below are for everyone who is signed in. They exist only if
/// the venue has turned the code on.
const getVenueCode = Endpoint<EmptyPayload, VenueCodeDto>.get(
  '/api/v1/venue-code',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: VenueCodeDto.fromJson,
  encodeResponse: _encodeCode,
);

/// `POST /api/v1/venue-code/renew`: makes a new code, so that the old one stops
/// working at once.
const renewVenueCode = Endpoint<EmptyPayload, VenueCodeDto>.post(
  '/api/v1/venue-code/renew',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: VenueCodeDto.fromJson,
  encodeResponse: _encodeCode,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeCode(VenueCodeDto value) => value.toJson();
