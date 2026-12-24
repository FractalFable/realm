import 'package:realm_protocol/realm_protocol.dart';

import 'stock.dart';

/// `GET /api/v1/stock`: everything that the venue counts. Everyone who is signed
/// in can call this, and everything down to [openContainer].
const getStock = Endpoint<EmptyPayload, StockListDto>.get(
  '/api/v1/stock',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: StockListDto.fromJson,
  encodeResponse: _encodeList,
);

/// `POST /api/v1/stock/count`: says how much there really is.
const countStock = Endpoint<CountStockRequest, EmptyPayload>.post(
  '/api/v1/stock/count',
  decodeRequest: CountStockRequest.fromJson,
  encodeRequest: _encodeCountStock,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/stock/receive`: adds what was delivered.
const receiveStock = Endpoint<ReceiveStockRequest, EmptyPayload>.post(
  '/api/v1/stock/receive',
  decodeRequest: ReceiveStockRequest.fromJson,
  encodeRequest: _encodeReceiveStock,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/stock/open`: opens the next container. What was
/// left in the old one is gone.
const openContainer = Endpoint<OpenContainerRequest, EmptyPayload>.post(
  '/api/v1/stock/open',
  decodeRequest: OpenContainerRequest.fromJson,
  encodeRequest: _encodeOpenContainer,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/stock/save`: adds something to count, or changes it.
/// This and the one below need an admin.
const saveStockItem = Endpoint<SaveStockItemRequest, EmptyPayload>.post(
  '/api/v1/stock/save',
  decodeRequest: SaveStockItemRequest.fromJson,
  encodeRequest: _encodeSaveStockItem,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/stock/delete`: stops counting something. Items on the
/// menu that were sold out because of it become available.
const deleteStockItem = Endpoint<StockIdRequest, EmptyPayload>.post(
  '/api/v1/stock/delete',
  decodeRequest: StockIdRequest.fromJson,
  encodeRequest: _encodeStockId,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeList(StockListDto value) => value.toJson();

Map<String, Object?> _encodeCountStock(CountStockRequest value) =>
    value.toJson();

Map<String, Object?> _encodeReceiveStock(ReceiveStockRequest value) =>
    value.toJson();

Map<String, Object?> _encodeOpenContainer(OpenContainerRequest value) =>
    value.toJson();

Map<String, Object?> _encodeSaveStockItem(SaveStockItemRequest value) =>
    value.toJson();

Map<String, Object?> _encodeStockId(StockIdRequest value) => value.toJson();
