import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

import '../repositories/venue_repository.dart';

/// Whether an app knows whose venue it is running for.
@immutable
sealed class VenueState {
  const VenueState();
}

/// The branding is on its way.
final class VenueLoading extends VenueState {
  /// Creates a loading state.
  const VenueLoading();
}

/// The branding could not be fetched.
final class VenueFailure extends VenueState {
  /// Creates a failure caused by [error].
  const VenueFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is VenueFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The app can start with the venue's own branding.
final class VenueReady extends VenueState {
  /// Creates a ready state for [bootstrap].
  const VenueReady(this.bootstrap);

  /// Branding and capabilities from the server.
  final VenueBootstrap bootstrap;

  @override
  bool operator ==(Object other) =>
      other is VenueReady && other.bootstrap == bootstrap;

  @override
  int get hashCode => bootstrap.hashCode;
}

/// Loads the venue's branding when an app starts.
class VenueCubit extends Cubit<VenueState> {
  /// Creates a cubit that has not loaded anything yet; call [load].
  VenueCubit(this._repository) : super(const VenueLoading());

  final VenueRepository _repository;
  int _latestLoad = 0;

  /// Fetches the branding. If called again meanwhile, only the last call
  /// counts.
  Future<void> load() async {
    final thisLoad = ++_latestLoad;
    emit(const VenueLoading());
    final result = await _repository.fetchBootstrap();
    if (isClosed || thisLoad != _latestLoad) {
      return;
    }
    emit(result.fold(onOk: VenueReady.new, onErr: VenueFailure.new));
  }

  /// Fetches the branding again while the app goes on, such as after an admin
  /// has changed it. If that fails, what is there stays.
  Future<void> refresh() async {
    final thisLoad = ++_latestLoad;
    final result = await _repository.fetchBootstrap();
    if (isClosed || thisLoad != _latestLoad) {
      return;
    }
    switch (result) {
      case Ok(:final value):
        emit(VenueReady(value));
      case Err(:final error) when state is! VenueReady:
        emit(VenueFailure(error));
      case Err():
        break;
    }
  }
}
