import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/staff_reservation_repository.dart';

/// What is known about the tables that guests want to reserve.
@immutable
sealed class StaffReservationsState {
  const StaffReservationsState();

  /// How many guests wait for an answer.
  int get waiting => 0;

  /// Whether there is one that still matters.
  bool get hasAny => false;

  /// The guests that staff expect soon, or that are late, by time.
  List<ReservationDto> get expected => const [];
}

/// The reservations are on their way.
final class StaffReservationsLoading extends StaffReservationsState {
  /// Creates a loading state.
  const StaffReservationsLoading();
}

/// The reservations never arrived.
final class StaffReservationsFailure extends StaffReservationsState {
  /// Creates a failure caused by [error].
  const StaffReservationsFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is StaffReservationsFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// Guests have reserved what is in [list].
final class StaffReservationsReady extends StaffReservationsState {
  /// Creates a ready state.
  StaffReservationsReady(
    this.list, {
    this.isOutdated = false,
    Set<String> sending = const {},
  }) : sending = Set.unmodifiable(sending);

  /// Everything that the server knows.
  final ReservationListDto list;

  /// Whether the server could not be reached since.
  final bool isOutdated;

  /// The ids of those that staff answer right now.
  final Set<String> sending;

  /// Those that still matter, by time. The server keeps them for longer.
  late final List<ReservationDto> current = List.unmodifiable(
    list.reservations.where(
      (one) => one.at.isAfter(list.now.subtract(const Duration(hours: 12))),
    ),
  );

  @override
  bool get hasAny => current.isNotEmpty;

  @override
  int get waiting => list.reservations
      .where((one) => one.status == .requested && one.at.isAfter(list.now))
      .length;

  @override
  late final List<ReservationDto> expected = List.unmodifiable(
    list.reservations.where(
      (one) =>
          one.status == .accepted &&
          one.at.isAfter(list.now.subtract(reservationLength)) &&
          // Until late in the evening, also if somebody looks in the morning.
          one.at.isBefore(list.now.add(const Duration(hours: 18))),
    ),
  );

  /// What else is planned at the table with this [tableId] while the guests of
  /// [reservation] are there.
  List<ReservationDto> othersAt(String tableId, ReservationDto reservation) => [
    for (final one in list.reservations)
      if (one.tableId == tableId &&
          one.id != reservation.id &&
          (one.status == .accepted || one.status == .arrived) &&
          one.at.difference(reservation.at).abs() < reservationLength)
        one,
  ];

  @override
  bool operator ==(Object other) =>
      other is StaffReservationsReady &&
      other.list == list &&
      other.isOutdated == isOutdated &&
      setEquals(other.sending, sending);

  @override
  int get hashCode =>
      Object.hash(list, isOutdated, Object.hashAllUnordered(sending));
}

/// Keeps the reservations up to date, and answers them.
class StaffReservationsCubit extends Cubit<StaffReservationsState> {
  /// Creates a cubit that knows nothing yet; call [start].
  ///
  /// It calls [onRefused] when the server no longer accepts this person.
  StaffReservationsCubit(
    this._repository, {
    required this.onRefused,
    this.pollEvery = const Duration(seconds: 20),
    this.refreshEvery = const Duration(minutes: 5),
  }) : super(const StaffReservationsLoading());

  final StaffReservationRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  /// How often it asks while there is no live connection, or while it could not
  /// get the last answer.
  final Duration pollEvery;

  /// How often it asks in any case, because what counts as soon or as over
  /// changes also if nothing happens.
  final Duration refreshEvery;

  final Set<String> _sending = {};
  StreamSubscription<LiveSignal>? _signals;
  Timer? _poll;
  Duration? _pollsEvery;
  bool _isLive = false;
  bool _fetchAgain = false;
  Future<void>? _fetching;

  /// Fetches the reservations, and listens for changes until the cubit closes.
  void start() {
    unawaited(refresh());
    _setLive(isLive: false);
    _signals ??= _repository.listen().listen((signal) {
      switch (signal) {
        case LiveConnected():
          _setLive(isLive: true);
          unawaited(refresh());
        case LiveLost():
          _setLive(isLive: false);
        case LiveReceived(:final event):
          // A table can have another name by now, or be gone.
          if (event.type case reservationsChangedEvent || tablesChangedEvent) {
            unawaited(refresh());
          }
      }
    });
  }

  void _setLive({required bool isLive}) {
    _isLive = isLive;
    _schedule();
  }

  /// Asks as often as it has to now.
  void _schedule() {
    final isUpToDate = switch (state) {
      StaffReservationsLoading() => true, // It is asking already.
      StaffReservationsFailure() => false,
      StaffReservationsReady(:final isOutdated) => !isOutdated,
    };
    final every = _isLive && isUpToDate ? refreshEvery : pollEvery;
    if (_pollsEvery != every) {
      _pollsEvery = every;
      _poll?.cancel();
      _poll = Timer.periodic(every, (_) => unawaited(refresh()));
    }
  }

  /// Fetches the reservations. If that fails, the last ones stay. If it is
  /// fetching already, it does so once more after that, because the answer on
  /// its way can be too old.
  Future<void> refresh() {
    _fetchAgain = true;
    return _fetching ??= _fetch().whenComplete(() => _fetching = null);
  }

  Future<void> _fetch() async {
    while (_fetchAgain && !isClosed) {
      _fetchAgain = false;
      final result = await _repository.fetch();
      _reportRefusal(result);
      if (!isClosed) {
        _take(result);
        if (_signals != null) {
          _schedule();
        }
      }
    }
  }

  /// Shows what arrived, or keeps what was there.
  void _take(ApiResult<ReservationListDto> result) {
    emit(switch ((result, state)) {
      (Ok(:final value), _) => StaffReservationsReady(value, sending: _sending),
      (Err(), StaffReservationsReady(:final list)) => StaffReservationsReady(
        list,
        isOutdated: true,
        sending: _sending,
      ),
      (Err(:final error), _) => StaffReservationsFailure(error),
    });
  }

  /// Tries again after a failure.
  Future<void> retry() {
    emit(const StaffReservationsLoading());
    return refresh();
  }

  /// Sends an answer to the guest of a reservation, as staff have [seen] it.
  /// Returns why that failed, or `null`. Does nothing while an earlier one about
  /// the same reservation is on its way.
  ///
  /// If somebody else has answered meanwhile, or the guest has cancelled, it
  /// sends nothing, because staff did not know that when they decided.
  Future<ApiError?> answer(
    ReservationDto seen,
    ReservationStatus status, {
    required String? tableId,
  }) async {
    final id = seen.id;
    if (_sending.contains(id)) {
      return null;
    }
    if (state case StaffReservationsReady(:final list)
        when !list.reservations.any(
          (one) =>
              one.id == id &&
              one.status == seen.status &&
              one.tableId == seen.tableId,
        )) {
      return ApiError(code: .conflict, message: 'It has changed meanwhile.');
    }
    _sending.add(id);
    _showSending();
    final result = await _repository.answer(
      AnswerReservationRequest(id: id, status: status, tableId: tableId),
    );
    if (!_reportRefusal(result) && !isClosed) {
      // Also after an error: the server may have stored it all the same.
      await refresh();
    }
    _sending.remove(id);
    if (!isClosed) {
      _showSending();
    }
    return result.errorOrNull;
  }

  void _showSending() {
    if (state case StaffReservationsReady(:final list, :final isOutdated)) {
      emit(
        StaffReservationsReady(list, isOutdated: isOutdated, sending: _sending),
      );
    }
  }

  /// Returns whether the server no longer accepts this person.
  bool _reportRefusal(ApiResult<Object?> result) {
    if (result.errorOrNull?.code case .unauthorized || .forbidden) {
      onRefused();
      return true;
    }
    return false;
  }

  @override
  Future<void> close() async {
    _poll?.cancel();
    await _signals?.cancel();
    await super.close();
  }
}
