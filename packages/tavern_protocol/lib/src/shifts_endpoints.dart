import 'package:realm_protocol/realm_protocol.dart';

import 'shifts.dart';

/// `POST /api/v1/shifts/week`: who works when during seven days. Everyone who
/// is signed in can call this. The first day is in the body, because `GET`
/// endpoints have no parameters.
const getSchedule = Endpoint<ScheduleRequest, ScheduleDto>.post(
  '/api/v1/shifts/week',
  decodeRequest: ScheduleRequest.fromJson,
  encodeRequest: _encodeRequest,
  decodeResponse: ScheduleDto.fromJson,
  encodeResponse: _encodeSchedule,
);

/// `POST /api/v1/shifts/save`: adds or changes a shift. This and all below need
/// an admin.
const saveShift = Endpoint<SaveShiftRequest, EmptyPayload>.post(
  '/api/v1/shifts/save',
  decodeRequest: SaveShiftRequest.fromJson,
  encodeRequest: _encodeSave,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/shifts/delete`: removes a shift for good.
const deleteShift = Endpoint<ShiftIdRequest, EmptyPayload>.post(
  '/api/v1/shifts/delete',
  decodeRequest: ShiftIdRequest.fromJson,
  encodeRequest: _encodeId,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/shifts/types/save`: adds or changes a kind of shift.
const saveShiftType = Endpoint<SaveShiftTypeRequest, EmptyPayload>.post(
  '/api/v1/shifts/types/save',
  decodeRequest: SaveShiftTypeRequest.fromJson,
  encodeRequest: _encodeSaveType,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/shifts/types/delete`: removes a kind of shift. Shifts stay.
const deleteShiftType = Endpoint<ShiftIdRequest, EmptyPayload>.post(
  '/api/v1/shifts/types/delete',
  decodeRequest: ShiftIdRequest.fromJson,
  encodeRequest: _encodeId,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeRequest(ScheduleRequest value) => value.toJson();

Map<String, Object?> _encodeSchedule(ScheduleDto value) => value.toJson();

Map<String, Object?> _encodeSave(SaveShiftRequest value) => value.toJson();

Map<String, Object?> _encodeSaveType(SaveShiftTypeRequest value) =>
    value.toJson();

Map<String, Object?> _encodeId(ShiftIdRequest value) => value.toJson();
