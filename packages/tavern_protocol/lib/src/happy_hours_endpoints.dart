import 'package:realm_protocol/realm_protocol.dart';

import 'happy_hours.dart';

/// `GET /api/v1/happy-hours`: every happy hour, also those that are not on now.
/// This and all below need an admin.
const getHappyHours = Endpoint<EmptyPayload, HappyHoursDto>.get(
  '/api/v1/happy-hours',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: HappyHoursDto.fromJson,
  encodeResponse: _encodeAll,
);

/// `POST /api/v1/happy-hours/save`: adds a happy hour, or changes the one with
/// its id.
const saveHappyHour = Endpoint<HappyHourDto, EmptyPayload>.post(
  '/api/v1/happy-hours/save',
  decodeRequest: HappyHourDto.fromJson,
  encodeRequest: _encodeOne,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/happy-hours/delete`: removes a happy hour. Orders keep their
/// prices.
const deleteHappyHour = Endpoint<HappyHourIdRequest, EmptyPayload>.post(
  '/api/v1/happy-hours/delete',
  decodeRequest: HappyHourIdRequest.fromJson,
  encodeRequest: _encodeId,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeAll(HappyHoursDto value) => value.toJson();

Map<String, Object?> _encodeOne(HappyHourDto value) => value.toJson();

Map<String, Object?> _encodeId(HappyHourIdRequest value) => value.toJson();
