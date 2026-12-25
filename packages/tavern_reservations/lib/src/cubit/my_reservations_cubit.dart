import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/reservation_repository.dart';
import '../storage/reservation_token_store.dart';

/// A guest's own reservations, by time, as far as the app knows.
@immutable
class MyReservationsState {
  /// Creates a state.
  MyReservationsState([
    List<MyReservationDto> reservations = const [],
    Set<OrderToken> cancelling = const {},
  ]) : reservations = List.unmodifiable(reservations),
       cancelling = Set.unmodifiable(cancelling);

  /// By time.
  final List<MyReservationDto> reservations;

  /// Those that are being cancelled right now.
  final Set<OrderToken> cancelling;

  /// The first one that may still take place, or `null`.
  MyReservationDto? get next => reservations
      .where((reservation) => reservation.status.isOpen)
      .firstOrNull;

  @override
  bool operator ==(Object other) =>
      other is MyReservationsState &&
      listEquals(other.reservations, reservations) &&
      setEquals(other.cancelling, cancelling);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(reservations),
    Object.hashAllUnordered(cancelling),
  );
}

/// Knows what became of the guest's reservations. While one may still take
/// place, it asks the server again every [interval].
class MyReservationsCubit extends Cubit<MyReservationsState> {
  /// Creates a cubit for the tokens in [_tokens]; call [refresh].
  MyReservationsCubit(
    this._repository,
    this._tokens, {
    this.interval = const Duration(seconds: 30),
  }) : super(MyReservationsState());

  final ReservationRepository _repository;
  final ReservationTokenStore _tokens;

  /// How long to wait between two questions.
  final Duration interval;

  Timer? _next;
  int _latest = 0;

  /// Asks the server. If it cannot be reached, the last answer stays. Forgets
  /// the tokens of those that the server no longer has.
  Future<void> refresh() async {
    _next?.cancel();
    final tokens = _tokens.load();
    if (tokens.isEmpty) {
      return;
    }
    final request = ++_latest;
    final result = await _repository.mine(tokens);
    if (isClosed || request != _latest) {
      return;
    }
    if (result.valueOrNull case final mine?) {
      final known = {for (final one in mine.reservations) one.token};
      // The same wish again would be another one.
      _tokens.unsure.removeWhere((token, _) => known.contains(token));
      final gone = tokens.toSet()
        ..removeAll(known)
        ..removeAll(_tokens.unsure.keys);
      if (gone.isNotEmpty) {
        _tokens.removeAll(gone);
      }
      emit(MyReservationsState(mine.reservations, state.cancelling));
    }
    // Also if nobody knows.
    if (state.next != null || _tokens.unsure.isNotEmpty || result is Err) {
      _next?.cancel();
      _next = Timer(interval, () => unawaited(refresh()));
    }
  }

  /// Shows what the server has just said about [reservation].
  void put(MyReservationDto reservation) {
    if (isClosed) {
      return;
    }
    _latest++; // An answer on its way can be too old.
    emit(
      MyReservationsState(
        [
          for (final old in state.reservations)
            if (old.token != reservation.token) old,
          reservation,
        ]..sort((a, b) => a.at.compareTo(b.at)),
        state.cancelling,
      ),
    );
    _next?.cancel();
    _next = Timer(interval, () => unawaited(refresh()));
  }

  /// Says that the guest does not come after all. Returns why that failed, or
  /// `null`. Does nothing while that is on its way already.
  Future<ApiError?> cancel(OrderToken token) async {
    if (state.cancelling.contains(token)) {
      return null;
    }
    emit(MyReservationsState(state.reservations, {...state.cancelling, token}));
    final result = await _repository.cancel(token);
    if (isClosed) {
      return result.errorOrNull;
    }
    emit(
      MyReservationsState(
        state.reservations,
        state.cancelling.difference({token}),
      ),
    );
    switch (result) {
      case Ok(:final value):
        put(value);
      case Err():
        // Staff may have said something else meanwhile.
        unawaited(refresh());
    }
    return result.errorOrNull;
  }

  @override
  Future<void> close() {
    _next?.cancel();
    return super.close();
  }
}
