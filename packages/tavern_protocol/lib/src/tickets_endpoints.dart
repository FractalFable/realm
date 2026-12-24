import 'package:realm_protocol/realm_protocol.dart';

import 'tickets.dart';

/// `GET /api/v1/tickets/open`: what the bar and the kitchen still have to make.
/// This and the next are for everyone who is signed in. They change with
/// `ordersChangedEvent`.
const getOpenTickets = Endpoint<EmptyPayload, TicketListDto>.get(
  '/api/v1/tickets/open',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: TicketListDto.fromJson,
  encodeResponse: _encodeList,
);

/// `POST /api/v1/tickets/finish`: a station has made its part of an order. The
/// order is then accepted, and ready once no other part is left. Finishing the
/// same part again changes nothing.
///
/// A `conflict` means that the order was cancelled, or that somebody marked all
/// of it as ready before.
const finishTicket = Endpoint<FinishTicketRequest, EmptyPayload>.post(
  '/api/v1/tickets/finish',
  decodeRequest: FinishTicketRequest.fromJson,
  encodeRequest: _encodeFinish,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeList(TicketListDto value) => value.toJson();

Map<String, Object?> _encodeFinish(FinishTicketRequest value) => value.toJson();
