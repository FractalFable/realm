import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Asks the staff to keep a table free.
abstract interface class ReservationRepository {
  /// Fetches when guests can come.
  Future<ApiResult<ReservationTimesDto>> times();

  /// Asks for a table. Sending the same token again is fine.
  Future<ApiResult<MyReservationDto>> request(
    RequestReservationRequest request,
  );

  /// Fetches the reservations with these [tokens], by time.
  Future<ApiResult<MyReservationsDto>> mine(List<OrderToken> tokens);

  /// Says that the guest does not come after all. Saying it twice is fine.
  Future<ApiResult<MyReservationDto>> cancel(OrderToken token);
}

/// Talks to the Tavern server.
final class ApiReservationRepository implements ReservationRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiReservationRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<ReservationTimesDto>> times() =>
      _api.call(getReservationTimes, const EmptyPayload());

  @override
  Future<ApiResult<MyReservationDto>> request(
    RequestReservationRequest request,
  ) => _api.call(requestReservation, request);

  @override
  Future<ApiResult<MyReservationsDto>> mine(List<OrderToken> tokens) async {
    const most = MyReservationsRequest.maxTokens;
    final found = <MyReservationDto>[];
    for (var start = 0; start < tokens.length; start += most) {
      final some = tokens.skip(start).take(most).toList();
      switch (await _api.call(getMyReservations, MyReservationsRequest(some))) {
        case Ok(:final value):
          found.addAll(value.reservations);
        case Err(:final error):
          return Err(error);
      }
    }
    return Ok(MyReservationsDto(found..sort((a, b) => a.at.compareTo(b.at))));
  }

  @override
  Future<ApiResult<MyReservationDto>> cancel(OrderToken token) =>
      _api.call(cancelReservation, CancelReservationRequest(token));
}

/// Keeps reservations in memory. For tests and previews.
class FakeReservationRepository implements ReservationRepository {
  /// Creates a fake where guests can come on these [days].
  FakeReservationRepository([this.days = const []]);

  /// When guests can come.
  List<ReservationDayDto> days;

  /// How the venue can send guests the answer.
  Set<MessageChannel> channels = const {};

  /// The reservations now, by their tokens.
  final Map<OrderToken, MyReservationDto> reservations = {};

  /// What guests have sent.
  final List<RequestReservationRequest> sent = [];

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// How often the guest's reservations were fetched.
  int fetches = 0;

  /// Staff answer the reservation with this [token], or the guest cancels it.
  MyReservationDto answer(OrderToken token, ReservationStatus status) {
    final MyReservationDto(:at, :guests) = reservations[token]!;
    return reservations[token] = MyReservationDto(
      token: token,
      at: at,
      guests: guests,
      status: status,
    );
  }

  Future<ApiResult<T>> _answer<T>(T Function() value) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    final result = error == null
        ? Ok<T, ApiError>(value())
        : Err<T, ApiError>(error);
    await delay;
    return result;
  }

  @override
  Future<ApiResult<ReservationTimesDto>> times() =>
      _answer(() => ReservationTimesDto(days, channels: channels));

  @override
  Future<ApiResult<MyReservationDto>> request(
    RequestReservationRequest request,
  ) {
    sent.add(request);
    return _answer(
      () => reservations[request.token] ??= MyReservationDto(
        token: request.token,
        at: request.at,
        guests: request.guests,
        status: .requested,
      ),
    );
  }

  @override
  Future<ApiResult<MyReservationsDto>> mine(List<OrderToken> tokens) {
    fetches++;
    return _answer(
      () =>
          MyReservationsDto([for (final token in tokens) ?reservations[token]]),
    );
  }

  @override
  Future<ApiResult<MyReservationDto>> cancel(OrderToken token) =>
      _answer(() => answer(token, .cancelled));
}
