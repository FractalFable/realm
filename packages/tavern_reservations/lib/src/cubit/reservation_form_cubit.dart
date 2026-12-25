import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/reservation_repository.dart';
import '../storage/reservation_token_store.dart';

/// Whether a guest can ask for a table.
@immutable
sealed class ReservationFormState {
  const ReservationFormState();
}

/// Nobody knows yet when guests can come.
final class ReservationFormLoading extends ReservationFormState {
  /// Creates a loading state.
  const ReservationFormLoading();
}

/// The times never arrived.
final class ReservationFormFailure extends ReservationFormState {
  /// Creates a failure caused by [error].
  const ReservationFormFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is ReservationFormFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The guest can choose.
final class ReservationFormReady extends ReservationFormState {
  /// Creates a ready state.
  ReservationFormReady(
    List<ReservationDayDto> days, {
    this.isSending = false,
    this.refusal,
    this.isUnsure = false,
  }) : days = List.unmodifiable(days);

  /// When guests can come. Empty if the venue takes nobody.
  final List<ReservationDayDto> days;

  /// Whether a wish is on its way to the staff.
  final bool isSending;

  /// Why the last wish did not get there, until the guest sends another.
  final ApiError? refusal;

  /// Whether that wish may have arrived although no answer came back.
  final bool isUnsure;

  @override
  bool operator ==(Object other) =>
      other is ReservationFormReady &&
      listEquals(other.days, days) &&
      other.isSending == isSending &&
      other.refusal == refusal &&
      other.isUnsure == isUnsure;

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(days), isSending, refusal, isUnsure);
}

/// Asks for a table.
class ReservationFormCubit extends Cubit<ReservationFormState> {
  /// Creates a cubit that knows no times yet; call [load]. It keeps the token
  /// of each wish in [_tokens], and calls [onSent] once staff have it, or
  /// [onLost] if that failed after the guest has left the page.
  ReservationFormCubit(
    this._repository,
    this._tokens, {
    required this.onSent,
    required this.onLost,
  }) : super(const ReservationFormLoading());

  final ReservationRepository _repository;
  final ReservationTokenStore _tokens;

  /// Called with what the server has stored.
  final void Function(MyReservationDto reservation) onSent;

  /// Called when a wish failed, or may have, and nothing here can say so.
  final VoidCallback onLost;

  /// The last wish, if its answer got lost.
  OrderToken? _lost;

  /// Returns whether a wish that looked lost has arrived after all, once
  /// something else has found it. The guest can ask for another one then.
  bool noticeArrival() {
    if ((state, _lost)
        case (ReservationFormReady(:final days, isUnsure: true), final lost?)
        when _tokens.hasArrived(lost)) {
      emit(ReservationFormReady(days));
      return true;
    }
    return false;
  }

  /// Fetches when guests can come.
  Future<void> load() async {
    emit(const ReservationFormLoading());
    final result = await _repository.times();
    if (!isClosed) {
      emit(switch (result) {
        Ok(:final value) => ReservationFormReady(value.days),
        Err(:final error) => ReservationFormFailure(error),
      });
    }
  }

  /// Asks for a table. Returns whether the staff have the wish. Does nothing if
  /// a text cannot be sent like that, or while another wish is on its way.
  Future<bool> send({
    required DateTime at,
    required int guests,
    required String name,
    required String phone,
    required String note,
  }) async {
    final goodName = normalizeReservationName(name);
    final goodPhone = normalizePhone(phone);
    final goodNote = normalizeOrderNote(note);
    final ready = state;
    if (ready is! ReservationFormReady ||
        ready.isSending ||
        goodName == null ||
        goodPhone == null ||
        goodNote != null && !isOrderNoteShort(goodNote)) {
      return false;
    }
    RequestReservationRequest wish(OrderToken token) =>
        RequestReservationRequest(
          token: token,
          at: at,
          guests: guests,
          name: goodName,
          phone: goodPhone,
          note: goodNote,
        );
    final unsure = _tokens.unsure.values
        .where((old) => mapEquals(wish(old.token).toJson(), old.toJson()))
        .firstOrNull;
    final request = unsure ?? wish(.random());
    emit(ReservationFormReady(ready.days, isSending: true));
    // Before it goes out, or the guest never hears of it if the page closes.
    _tokens
      ..add(request.token)
      ..unsure[request.token] = request;
    final result = await _repository.request(request);
    var isUnsure = false;
    switch (result) {
      case Ok(:final value):
        _tokens.unsure.remove(request.token);
        _tokens.add(request.token); // Another wish can have hidden this one.
        onSent(value);
      case Err(:final error):
        isUnsure = switch (error.code) {
          .networkError || .serviceUnavailable || .internalError => true,
          // It says nothing about an earlier try.
          .rateLimited => unsure != null,
          _ => false,
        };
        if (!isUnsure) {
          _tokens.unsure.remove(request.token);
          _tokens.removeAll({request.token});
        }
    }
    // A look at the guest's reservations can have found it before this.
    final isStored =
        result.isOk || isUnsure && _tokens.hasArrived(request.token);
    if (isClosed) {
      if (!isStored) {
        onLost();
      }
      return isStored;
    }
    _lost = isUnsure ? request.token : null;
    emit(
      isStored
          ? ReservationFormReady(ready.days)
          : ReservationFormReady(
              ready.days,
              refusal: result.errorOrNull,
              isUnsure: isUnsure,
            ),
    );
    if (result.errorOrNull?.fieldErrors.containsKey('at') ?? false) {
      await _loadAgain();
    }
    return isStored;
  }

  /// Fetches the times once more, because the server knows better. What the
  /// guest has typed and the refusal stay.
  Future<void> _loadAgain() async {
    final result = await _repository.times();
    if (state
        case ReservationFormReady(
          :final isSending,
          :final refusal,
          :final isUnsure,
        )
        when !isClosed) {
      if (result.valueOrNull case final times?) {
        emit(
          ReservationFormReady(
            times.days,
            isSending: isSending,
            refusal: refusal,
            isUnsure: isUnsure,
          ),
        );
      }
    }
  }
}
