import 'dart:async';

import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Reads what guests have reserved, and answers them.
abstract interface class StaffReservationRepository {
  /// Fetches every reservation that the server still has, by time.
  Future<ApiResult<ReservationListDto>> fetch();

  /// Accepts or declines a reservation, gives it a table, or says that the
  /// guests are here.
  Future<ApiResult<void>> answer(AnswerReservationRequest request);

  /// Says when to fetch again. The connection lasts as long as somebody
  /// listens.
  Stream<LiveSignal> listen();
}

/// Talks to the Tavern server.
final class ApiStaffReservationRepository
    implements StaffReservationRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiStaffReservationRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<ReservationListDto>> fetch() =>
      _api.call(getReservations, const EmptyPayload());

  @override
  Future<ApiResult<void>> answer(AnswerReservationRequest request) =>
      _api.call(answerReservation, request);

  @override
  Stream<LiveSignal> listen() =>
      LiveConnection(config: _api.config, path: liveUpdatesPath).signals;
}

/// Keeps the reservations in memory. For tests and previews.
class FakeStaffReservationRepository implements StaffReservationRepository {
  /// Creates a fake at a venue whose clock shows [now].
  FakeStaffReservationRepository({
    required this.now,
    List<ReservationDto> reservations = const [],
    this.tables = const [],
  }) : reservations = [...reservations];

  /// What the venue's own clock shows, as if that were UTC.
  DateTime now;

  /// The reservations now.
  final List<ReservationDto> reservations;

  /// The tables of the venue.
  final List<ReservationTableDto> tables;

  /// How the venue sends guests the answer, and how that goes.
  ReservationMessageDto? nextMessage;

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// How often the reservations were fetched.
  int fetches = 0;

  final StreamController<LiveSignal> _live = StreamController.broadcast();

  /// Whether somebody listens.
  bool get isListening => _live.hasListener;

  /// Sends [signal] to whoever listens.
  void say(LiveSignal signal) => _live.add(signal);

  /// A guest asks for a table.
  void arrive(ReservationDto reservation) {
    reservations.add(reservation);
    announce(reservationsChangedEvent);
  }

  /// Sends an event of this [type] to whoever listens.
  void announce(String type) => say(
    LiveReceived(
      LiveEvent(type: type, eventId: type, occurredAt: DateTime.now()),
    ),
  );

  /// Ends the connection.
  Future<void> close() => _live.close();

  Future<ApiResult<T>> _answer<T>(T value) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? Ok(value) : Err(error);
  }

  @override
  Future<ApiResult<ReservationListDto>> fetch() {
    fetches++;
    return _answer(
      ReservationListDto(
        now: now,
        reservations: [...reservations]..sort((a, b) => a.at.compareTo(b.at)),
        tables: tables,
      ),
    );
  }

  @override
  Future<ApiResult<void>> answer(AnswerReservationRequest request) {
    if (errors.isNotEmpty) {
      return _answer(null);
    }
    final index = reservations.indexWhere((one) => one.id == request.id);
    if (index < 0 || !reservations[index].status.canBecome(request.status)) {
      errors.add(
        ApiError(code: index < 0 ? .notFound : .conflict, message: 'No.'),
      );
      return _answer(null);
    }
    final ReservationDto(
      :id,
      :at,
      :guests,
      :name,
      :phone,
      :note,
      :email,
      status: old,
      message: oldMessage,
    ) = reservations[index];
    reservations[index] = ReservationDto(
      id: id,
      at: at,
      guests: guests,
      name: name,
      phone: phone,
      note: note,
      status: request.status,
      // Like the server, which keeps no table for guests who do not come.
      tableId: request.status == .declined ? null : request.tableId,
      email: email,
      message: request.status == old
          ? oldMessage
          : request.status == .arrived || old == .arrived
          ? null
          : nextMessage,
    );
    return _answer(null);
  }

  @override
  Stream<LiveSignal> listen() => _live.stream;
}
