import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

import 'reservations.dart';

/// `GET /api/v1/reservations/times`: when guests can ask for a table. For
/// everyone. All of these exist only if the venue takes reservations.
const getReservationTimes = Endpoint<EmptyPayload, ReservationTimesDto>.get(
  '/api/v1/reservations/times',
  requiresAuth: false,
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: ReservationTimesDto.fromJson,
  encodeResponse: _encodeTimes,
);

/// `POST /api/v1/reservations`: a guest asks for a table. For everyone. Sending
/// the same token again changes nothing, and answers with what is there.
///
/// It answers with a conflict that names `at` if guests cannot come then, or
/// `reservations` if too many wait for an answer already.
const requestReservation =
    Endpoint<RequestReservationRequest, MyReservationDto>.post(
      '/api/v1/reservations',
      requiresAuth: false,
      decodeRequest: RequestReservationRequest.fromJson,
      encodeRequest: _encodeRequest,
      decodeResponse: MyReservationDto.fromJson,
      encodeResponse: _encodeMine,
    );

/// `POST /api/v1/reservations/mine`: what became of a guest's reservations. The
/// tokens are in the body to keep them out of access logs.
const getMyReservations =
    Endpoint<MyReservationsRequest, MyReservationsDto>.post(
      '/api/v1/reservations/mine',
      requiresAuth: false,
      decodeRequest: MyReservationsRequest.fromJson,
      encodeRequest: _encodeTokens,
      decodeResponse: MyReservationsDto.fromJson,
      encodeResponse: _encodeAllMine,
    );

/// `POST /api/v1/reservations/cancel`: the guest does not come after all.
/// Conflicts if they are there or staff have declined. Repeating it is fine.
const cancelReservation =
    Endpoint<CancelReservationRequest, MyReservationDto>.post(
      '/api/v1/reservations/cancel',
      requiresAuth: false,
      decodeRequest: CancelReservationRequest.fromJson,
      encodeRequest: _encodeCancel,
      decodeResponse: MyReservationDto.fromJson,
      encodeResponse: _encodeMine,
    );

/// `GET /api/v1/reservations`: everything that guests have asked for. This and
/// the one below are for everyone who is signed in.
const getReservations = Endpoint<EmptyPayload, ReservationListDto>.get(
  '/api/v1/reservations',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: ReservationListDto.fromJson,
  encodeResponse: _encodeList,
);

/// `POST /api/v1/reservations/answer`: accepts or declines a reservation, gives
/// it a table, or says that the guests are here. It answers with a conflict if
/// [ReservationStatus.canBecome] does not allow that.
const answerReservation = Endpoint<AnswerReservationRequest, EmptyPayload>.post(
  '/api/v1/reservations/answer',
  decodeRequest: AnswerReservationRequest.fromJson,
  encodeRequest: _encodeAnswer,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeTimes(ReservationTimesDto value) => value.toJson();

Map<String, Object?> _encodeRequest(RequestReservationRequest value) =>
    value.toJson();

Map<String, Object?> _encodeMine(MyReservationDto value) => value.toJson();

Map<String, Object?> _encodeTokens(MyReservationsRequest value) =>
    value.toJson();

Map<String, Object?> _encodeAllMine(MyReservationsDto value) => value.toJson();

Map<String, Object?> _encodeCancel(CancelReservationRequest value) =>
    value.toJson();

Map<String, Object?> _encodeList(ReservationListDto value) => value.toJson();

Map<String, Object?> _encodeAnswer(AnswerReservationRequest value) =>
    value.toJson();
