import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/integration_repository.dart';

/// What is known about the venue's API keys.
@immutable
sealed class IntegrationsState {
  const IntegrationsState();
}

/// The list is on its way.
final class IntegrationsLoading extends IntegrationsState {
  /// Creates a loading state.
  const IntegrationsLoading();
}

/// The list could not be fetched.
final class IntegrationsFailure extends IntegrationsState {
  /// Creates a failure caused by [error].
  const IntegrationsFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is IntegrationsFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The services as the server knows them.
final class IntegrationsReady extends IntegrationsState {
  /// Creates a ready state for [list].
  const IntegrationsReady(this.list);

  /// Every service, and whether it has a key.
  final IntegrationListDto list;

  @override
  bool operator ==(Object other) =>
      other is IntegrationsReady && other.list == list;

  @override
  int get hashCode => list.hashCode;
}

/// Shows which services have a key, and changes the keys on the server. No
/// state ever holds a key.
class IntegrationsCubit extends Cubit<IntegrationsState> {
  /// Creates a cubit that has not loaded anything yet; call [load].
  ///
  /// It calls [onRefused] when the server no longer accepts the admin, whose
  /// session or confirmed password has then ended.
  IntegrationsCubit(this._repository, {required this.onRefused})
    : super(const IntegrationsLoading());

  final IntegrationRepository _repository;

  /// Called when the server refuses the admin.
  final void Function() onRefused;

  int _latestFetch = 0;

  /// Fetches the list.
  Future<void> load() async {
    if (isClosed) {
      return;
    }
    emit(const IntegrationsLoading());
    await _fetch();
  }

  /// Saves the [key] of [provider] instead of the one before.
  Future<ApiResult<EmptyPayload>> save(
    IntegrationProvider provider,
    String key,
  ) => _change(() => _repository.save(.new(provider: provider, key: key)));

  /// Deletes the key of [provider].
  Future<ApiResult<EmptyPayload>> delete(IntegrationProvider provider) =>
      _change(() => _repository.delete(provider));

  Future<ApiResult<EmptyPayload>> _change(
    Future<ApiResult<EmptyPayload>> Function() send,
  ) async {
    final result = await send();
    if (_isRefusal(result)) {
      onRefused(); // Also after closing. Fetching would only be refused too.
    } else if (!isClosed) {
      // Also after an error: the list may be out of date, and that is why.
      unawaited(_fetch());
    }
    return result;
  }

  Future<void> _fetch() async {
    final thisFetch = ++_latestFetch;
    final result = await _repository.fetch();
    if (!isClosed && thisFetch == _latestFetch) {
      switch (result) {
        case Ok(:final value):
          emit(IntegrationsReady(value));
        case Err(:final error) when state is! IntegrationsReady:
          emit(IntegrationsFailure(error));
        case Err():
          break; // Better the last list than none.
      }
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
