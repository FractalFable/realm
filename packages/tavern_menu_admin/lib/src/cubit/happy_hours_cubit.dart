import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/menu_admin_repository.dart';

/// What is known about the happy hours: `null` while nothing is, what the server
/// said last, or why it said nothing.
typedef HappyHoursState = ApiResult<HappyHoursDto>?;

/// Shows an admin when things cost less, and changes it.
///
/// Every change fetches all of them again, because others may work on it too.
class HappyHoursCubit extends Cubit<HappyHoursState> {
  /// Creates a cubit that has not loaded anything yet; call [load].
  HappyHoursCubit(
    this._repository, {
    required this.onRefused,
    required this.onChanged,
  }) : super(null);

  final MenuAdminRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  /// Called after a change, which can also change what things cost now.
  final void Function() onChanged;

  int _latestFetch = 0;

  /// Fetches them. If that fails, those from before stay, but not after a
  /// change, or somebody would look at the old ones and make it again.
  Future<void> load({bool isAfterChange = false}) async {
    final thisFetch = ++_latestFetch;
    final result = await _repository.fetchHappyHours();
    if (isClosed || thisFetch != _latestFetch) {
      return;
    }
    _checkRefused(result);
    if (result.isOk || isAfterChange || !(state?.isOk ?? false)) {
      emit(result);
    }
  }

  /// Adds or changes one.
  Future<ApiResult<void>> save(HappyHourDto happyHour) =>
      _change(_repository.saveHappyHour(happyHour));

  /// Deletes one.
  Future<ApiResult<void>> delete(String id) =>
      _change(_repository.deleteHappyHour(id));

  Future<ApiResult<void>> _change(Future<ApiResult<void>> sending) async {
    final result = await sending;
    _checkRefused(result);
    if (!isClosed) {
      // Also after an error: what is here may be out of date.
      unawaited(load(isAfterChange: result.isOk));
      onChanged();
    }
    return result;
  }

  void _checkRefused(ApiResult<void> result) {
    if (result.errorOrNull?.code case .unauthorized || .forbidden) {
      onRefused();
    }
  }
}
