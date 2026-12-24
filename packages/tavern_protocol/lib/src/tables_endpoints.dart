import 'package:realm_protocol/realm_protocol.dart';

import 'tables.dart';

/// `POST /api/v1/tables/find`: which table a scanned code belongs to. Anyone
/// can call this. The code is in the body to keep it out of access logs.
const findTable = Endpoint<FindTableRequest, GuestTableDto>.post(
  '/api/v1/tables/find',
  requiresAuth: false,
  decodeRequest: FindTableRequest.fromJson,
  encodeRequest: _encodeFind,
  decodeResponse: GuestTableDto.fromJson,
  encodeResponse: _encodeGuestTable,
);

/// `GET /api/v1/tables`: every table with its code. This and all below need an
/// admin.
const getTables = Endpoint<EmptyPayload, TableListDto>.get(
  '/api/v1/tables',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: TableListDto.fromJson,
  encodeResponse: _encodeList,
);

/// `POST /api/v1/tables/save`: adds or changes a table.
const saveTable = Endpoint<SaveTableRequest, EmptyPayload>.post(
  '/api/v1/tables/save',
  decodeRequest: SaveTableRequest.fromJson,
  encodeRequest: _encodeSave,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/tables/plan`: puts tables on the floor plan, all or none.
/// Tables that are gone by now are left out.
const saveFloorPlan = Endpoint<SavePlanRequest, EmptyPayload>.post(
  '/api/v1/tables/plan',
  decodeRequest: SavePlanRequest.fromJson,
  encodeRequest: _encodePlan,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/tables/new-code`: gives a table another code, so that the
/// printed one stops working.
const renewTableCode = Endpoint<TableIdRequest, EmptyPayload>.post(
  '/api/v1/tables/new-code',
  decodeRequest: TableIdRequest.fromJson,
  encodeRequest: _encodeId,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/tables/delete`: removes a table for good.
const deleteTable = Endpoint<TableIdRequest, EmptyPayload>.post(
  '/api/v1/tables/delete',
  decodeRequest: TableIdRequest.fromJson,
  encodeRequest: _encodeId,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeFind(FindTableRequest value) => value.toJson();

Map<String, Object?> _encodeGuestTable(GuestTableDto value) => value.toJson();

Map<String, Object?> _encodeList(TableListDto value) => value.toJson();

Map<String, Object?> _encodeSave(SaveTableRequest value) => value.toJson();

Map<String, Object?> _encodePlan(SavePlanRequest value) => value.toJson();

Map<String, Object?> _encodeId(TableIdRequest value) => value.toJson();
