import 'package:realm_protocol/realm_protocol.dart';

import 'checklists.dart';

/// `GET /api/v1/checklists`: all checklists, and what is done in the rounds that
/// can still be open. This and the two below are for everyone who is signed in.
const getChecklists = Endpoint<EmptyPayload, ChecklistsDto>.get(
  '/api/v1/checklists',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: ChecklistsDto.fromJson,
  encodeResponse: _encodeChecklists,
);

/// `POST /api/v1/checklists/day`: all checklists, and what was done on one day.
/// The day is in the body, because `GET` endpoints have no parameters.
const getChecklistDay = Endpoint<ChecklistDayRequest, ChecklistsDto>.post(
  '/api/v1/checklists/day',
  decodeRequest: ChecklistDayRequest.fromJson,
  encodeRequest: _encodeDay,
  decodeResponse: ChecklistsDto.fromJson,
  encodeResponse: _encodeChecklists,
);

/// `POST /api/v1/checklists/tick`: ticks a task off, or takes that back.
///
/// It answers with a conflict if the round is not open, or if an admin has
/// changed the checklist and it no longer has this round or task.
const tickTask = Endpoint<TickTaskRequest, EmptyPayload>.post(
  '/api/v1/checklists/tick',
  decodeRequest: TickTaskRequest.fromJson,
  encodeRequest: _encodeTick,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/checklists/save`: adds or changes a checklist. This and the one
/// below need an admin.
const saveChecklist = Endpoint<SaveChecklistRequest, EmptyPayload>.post(
  '/api/v1/checklists/save',
  decodeRequest: SaveChecklistRequest.fromJson,
  encodeRequest: _encodeSave,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/checklists/delete`: removes a checklist for good, with all that
/// was done.
const deleteChecklist = Endpoint<ChecklistIdRequest, EmptyPayload>.post(
  '/api/v1/checklists/delete',
  decodeRequest: ChecklistIdRequest.fromJson,
  encodeRequest: _encodeId,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeChecklists(ChecklistsDto value) => value.toJson();

Map<String, Object?> _encodeDay(ChecklistDayRequest value) => value.toJson();

Map<String, Object?> _encodeTick(TickTaskRequest value) => value.toJson();

Map<String, Object?> _encodeSave(SaveChecklistRequest value) => value.toJson();

Map<String, Object?> _encodeId(ChecklistIdRequest value) => value.toJson();
