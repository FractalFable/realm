import 'package:realm_protocol/realm_protocol.dart';

import 'table_calls.dart';

/// `POST /api/v1/calls`: a guest calls the staff to their table. Anyone who has
/// the table's code can call this. Asking twice for the same is one call.
const callStaff = Endpoint<CallStaffRequest, EmptyPayload>.post(
  '/api/v1/calls',
  requiresAuth: false,
  decodeRequest: CallStaffRequest.fromJson,
  encodeRequest: _encodeCall,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/calls/mine`: which calls from a guest's table are still open.
/// The code is in the body to keep it out of access logs.
const getMyTableCalls = Endpoint<MyTableCallsRequest, MyTableCallsDto>.post(
  '/api/v1/calls/mine',
  requiresAuth: false,
  decodeRequest: MyTableCallsRequest.fromJson,
  encodeRequest: _encodeMine,
  decodeResponse: MyTableCallsDto.fromJson,
  encodeResponse: _encodeMyCalls,
);

/// `GET /api/v1/calls/open`: every call that nobody has finished yet. This and
/// all below are for everyone who is signed in.
const getOpenTableCalls = Endpoint<EmptyPayload, TableCallListDto>.get(
  '/api/v1/calls/open',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: TableCallListDto.fromJson,
  encodeResponse: _encodeList,
);

/// `POST /api/v1/calls/done`: takes a call off the list. Also fine if someone
/// else has done so already.
const finishTableCall = Endpoint<FinishTableCallRequest, EmptyPayload>.post(
  '/api/v1/calls/done',
  decodeRequest: FinishTableCallRequest.fromJson,
  encodeRequest: _encodeFinish,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeCall(CallStaffRequest value) => value.toJson();

Map<String, Object?> _encodeMine(MyTableCallsRequest value) => value.toJson();

Map<String, Object?> _encodeMyCalls(MyTableCallsDto value) => value.toJson();

Map<String, Object?> _encodeList(TableCallListDto value) => value.toJson();

Map<String, Object?> _encodeFinish(FinishTableCallRequest value) =>
    value.toJson();
