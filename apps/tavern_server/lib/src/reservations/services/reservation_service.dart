import 'dart:async';

import 'package:realm_auth/realm_auth.dart' show hashSecretToken;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/venue_clock.dart';
import '../../venue/repositories/venue_repository.dart';
import '../repositories/reservation_repository.dart';
import 'reservation_days.dart';
import 'reservation_messenger.dart';

/// Lets guests ask for a table, and staff answer.
class ReservationService(
  final ReservationRepository _reservations,
  final VenueRepository _venue,
  final VenueClock _clock, {

  /// Tells guests what staff have answered.
  required final ReservationMessenger _messenger,

  /// Called after every change is stored, such as to tell the staff's screens.
  final void Function()? _onChanged,

  /// Called after a guest has asked for a table, but not when they repeat it.
  final void Function()? _onRequested,
}) {
  /// When guests can come.
  Future<ReservationTimesDto> times() async => ReservationTimesDto(
    reservationDays(
      (await _venue.load()).openingHours,
      (await _clock.now()).local,
    ),
    channels: await _messenger.channels(),
  );

  /// Asks for a table. Sending the same token again changes nothing. If the venue
  /// [takesNew] ones no longer, only those that are there are answered.
  Future<ApiResult<MyReservationDto>> request(
    RequestReservationRequest request, {
    bool takesNew = true,
  }) async {
    final venue = await _venue.load();
    final now = await _clock.now();
    final at = request.at;
    final canCome = reservationDays(venue.openingHours, now.local).any(
      (day) => day.times.any(
        (minutes) => day.date.add(Duration(minutes: minutes)) == at,
      ),
    );
    final result = await _reservations.add(
      request,
      tokenHash: hashSecretToken(request.token.value),
      now: now,
      refusal: switch (canCome) {
        _ when !takesNew => reservationsTurnedOff,
        false => _notThen,
        true => null,
      },
    );
    if (result.valueOrNull?.isNew ?? false) {
      _onRequested?.call();
    }
    return _announced(request.token, result);
  }

  /// What became of a guest's reservations.
  Future<MyReservationsDto> mine(MyReservationsRequest request) async {
    final found = await _reservations.withTokens([
      for (final token in request.tokens) hashSecretToken(token.value),
    ], await _clock.now());
    return MyReservationsDto([
      for (final MapEntry(key: index, value: reservation) in found.entries)
        _dto(request.tokens[index], reservation),
    ]);
  }

  /// The guest does not come after all.
  Future<ApiResult<MyReservationDto>> cancel(
    CancelReservationRequest request,
  ) async => _announced(
    request.token,
    await _reservations.cancel(
      hashSecretToken(request.token.value),
      await _clock.now(),
    ),
  );

  /// Everything that guests have asked for.
  Future<ReservationListDto> all() async =>
      await _reservations.all(await _clock.now());

  /// Stores what staff say.
  Future<ApiResult<void>> answer(AnswerReservationRequest request) async {
    final result = await _reservations.answer(
      request,
      await _clock.now(),
      channels: await _messenger.channels(),
    );
    if (result.valueOrNull ?? false) {
      _onChanged?.call();
      // Staff do not wait for it. They see later how it went.
      unawaited(sendMessages());
    }
    return result;
  }

  /// Sends the messages that are due. Call it now and then, for those that did
  /// not go out at once. Never fails.
  Future<void> sendMessages() => _messenger.sendDue();

  /// Waits for the message that is just going out, and sends no more.
  Future<void> close() => _messenger.close();

  /// Deletes what nobody needs any more. Call it now and then.
  Future<void> forgetOld() async =>
      await _reservations.forgetOld(await _clock.now());

  /// Tells the others, if [result] says that something is new.
  ApiResult<MyReservationDto> _announced(
    OrderToken token,
    ApiResult<({GuestReservation reservation, bool isNew})> result,
  ) {
    if (result.valueOrNull?.isNew ?? false) {
      _onChanged?.call();
    }
    return result.map((stored) => _dto(token, stored.reservation));
  }

  static MyReservationDto _dto(
    OrderToken token,
    GuestReservation reservation,
  ) => MyReservationDto(
    token: token,
    at: reservation.at,
    guests: reservation.guests,
    status: reservation.status,
  );
}

/// Says that the venue takes no reservations now.
final reservationsTurnedOff = ApiError(
  code: .notFound,
  message: 'This venue has turned this off.',
);

final _notThen = ApiError(
  code: .conflict,
  message: 'Guests cannot come at this time.',
  fieldErrors: const {'at': 'unavailable'},
);
