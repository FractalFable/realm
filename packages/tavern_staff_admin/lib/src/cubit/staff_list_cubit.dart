import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/staff_repository.dart';

/// What is known about the staff.
@immutable
sealed class StaffListState {
  const StaffListState();
}

/// The list is on its way.
final class StaffListLoading extends StaffListState {
  /// Creates a loading state.
  const StaffListLoading();
}

/// The list could not be fetched.
final class StaffListFailure extends StaffListState {
  /// Creates a failure caused by [error].
  const StaffListFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is StaffListFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The staff as the server knows them.
final class StaffListReady extends StaffListState {
  /// Creates a ready state for [list].
  const StaffListReady(this.list);

  /// Everyone, and the idle limit.
  final StaffListDto list;

  @override
  bool operator ==(Object other) =>
      other is StaffListReady && other.list == list;

  @override
  int get hashCode => list.hashCode;
}

/// Shows the staff, and changes them on the server.
///
/// Every change fetches the list again, because another admin may work on it
/// too.
class StaffListCubit extends Cubit<StaffListState> {
  /// Creates a cubit that has not loaded anything yet; call [load].
  ///
  /// It calls [onRefused] when the server no longer accepts the admin, whose
  /// session or confirmed password has then ended.
  StaffListCubit(this._repository, {required this.onRefused})
    : super(const StaffListLoading());

  final StaffRepository _repository;

  /// Called when the server refuses the admin.
  final void Function() onRefused;

  int _latestFetch = 0;

  /// Fetches the staff.
  Future<void> load() async {
    if (isClosed) {
      return;
    }
    emit(const StaffListLoading());
    await _fetch();
  }

  /// Adds someone, and returns the secret for their invite link.
  Future<ApiResult<StaffInviteDto>> add(AddStaffRequest request) =>
      _change(() => _repository.add(request));

  /// Changes one thing about someone.
  Future<ApiResult<StaffMemberDto>> update(UpdateStaffRequest request) =>
      _change(() => _repository.update(request));

  /// Makes a new invite link. The old password and link stop working.
  Future<ApiResult<StaffInviteDto>> inviteAgain(String accountId) =>
      _change(() => _repository.inviteAgain(accountId));

  /// Sets after how many unused minutes people are signed out.
  Future<ApiResult<EmptyPayload>> setIdleLimit(int minutes) =>
      _change(() => _repository.setIdleLimit(minutes));

  Future<ApiResult<T>> _change<T>(Future<ApiResult<T>> Function() send) async {
    final result = await send();
    if (!isClosed) {
      if (_isRefusal(result)) {
        onRefused(); // Fetching would only be refused as well.
      } else {
        // Also after an error: the list may be out of date, and that is why.
        unawaited(_fetch());
      }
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
        emit(StaffListReady(value));
      case Err(:final error) when state is! StaffListReady:
        emit(StaffListFailure(error));
      case Err():
        break; // Better the last list than none.
    }
    if (_isRefusal(result)) {
      onRefused(); // Last, because it may close this cubit.
    }
  }

  static bool _isRefusal(ApiResult<Object?> result) =>
      switch (result.errorOrNull?.code) {
        .unauthorized || .forbidden => true,
        _ => false,
      };
}
