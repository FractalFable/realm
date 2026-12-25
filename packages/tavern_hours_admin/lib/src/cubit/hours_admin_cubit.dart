import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/hours_admin_repository.dart';

/// What is known about when the venue is open.
@immutable
sealed class HoursAdminState {
  const HoursAdminState();
}

/// The hours are on their way.
final class HoursAdminLoading extends HoursAdminState {
  /// Creates a loading state.
  const HoursAdminLoading();
}

/// The hours could not be fetched.
final class HoursAdminFailure extends HoursAdminState {
  /// Creates a failure caused by [error].
  const HoursAdminFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is HoursAdminFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The hours as the server knows them.
final class HoursAdminReady extends HoursAdminState {
  /// Creates a ready state for [hours].
  const HoursAdminReady(this.hours);

  /// The normal week and the special days.
  final OpeningHoursDto hours;

  @override
  bool operator ==(Object other) =>
      other is HoursAdminReady && other.hours == hours;

  @override
  int get hashCode => hours.hashCode;
}

/// Shows when the venue is open, and changes it on the server.
class HoursAdminCubit extends Cubit<HoursAdminState> {
  /// Creates a cubit that has not loaded anything yet; call [load].
  ///
  /// It calls [onRefused] when the server no longer accepts this person: their
  /// session has ended, or they are no longer an admin.
  HoursAdminCubit(this._repository, {required this.onRefused})
    : super(const HoursAdminLoading());

  final HoursAdminRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  int _latestFetch = 0;

  /// Fetches the hours.
  Future<void> load() async {
    if (isClosed) {
      return;
    }
    emit(const HoursAdminLoading());
    await _fetch();
  }

  /// Changes the hours of a normal week.
  Future<ApiResult<void>> saveWeek(SaveWeeklyHoursRequest request) =>
      _change(() => _repository.saveWeek(request));

  /// Changes the days with other hours.
  Future<ApiResult<void>> changeSpecialDays(ChangeSpecialDaysRequest request) =>
      _change(() => _repository.changeSpecialDays(request));

  /// Returns once the new hours are here too, unless another change follows.
  /// Looks also after an error, because the server may have made the change, or
  /// somebody else has made one that is in the way.
  Future<ApiResult<void>> _change(
    Future<ApiResult<void>> Function() send,
  ) async {
    final result = await send();
    if (isRefusal(result.errorOrNull)) {
      onRefused(); // Also after the person has left this page.
    } else if (!isClosed) {
      await _fetch();
    }
    return result;
  }

  Future<void> _fetch() async {
    final thisFetch = ++_latestFetch;
    final result = await _repository.fetch();
    if (isClosed || thisFetch != _latestFetch) {
      return;
    }
    switch (result) {
      case Ok(:final value):
        emit(HoursAdminReady(value));
      case Err(:final error) when state is! HoursAdminReady:
        emit(HoursAdminFailure(error));
      case Err():
        break; // Better the last hours than none.
    }
  }
}

/// Whether the server no longer accepts this person.
bool isRefusal(ApiError? error) => switch (error?.code) {
  .unauthorized || .forbidden => true,
  _ => false,
};
