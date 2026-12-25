import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/health_repository.dart';

/// What is known about the server.
@immutable
sealed class HealthState {
  const HealthState();
}

/// The answer is on its way.
final class HealthLoading extends HealthState {
  /// Creates a loading state.
  const HealthLoading();
}

/// There is no answer, which says something about the server too.
final class HealthFailure extends HealthState {
  /// Creates a failure caused by [error].
  const HealthFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is HealthFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The server has answered with [health].
final class HealthReady extends HealthState {
  /// Creates a ready state.
  const HealthReady(this.health);

  /// How everything was doing then.
  final ServerHealthDto health;

  @override
  bool operator ==(Object other) =>
      other is HealthReady && other.health == health;

  @override
  int get hashCode => health.hashCode;
}

/// Asks the server how it is doing.
class HealthCubit extends Cubit<HealthState> {
  /// Creates a cubit that knows nothing yet; call [load].
  ///
  /// It calls [onRefused] when the server no longer accepts this person: their
  /// session has ended, or they are no longer an admin.
  HealthCubit(this._repository, {required this.onRefused})
    : super(const HealthLoading());

  final HealthRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  int _latest = 0;

  /// Asks again. Shows nothing meanwhile, because an old answer would look as
  /// if everything still worked.
  Future<void> load() async {
    if (isClosed) {
      return;
    }
    emit(const HealthLoading());
    final request = ++_latest;
    final result = await _repository.fetch();
    if (result.errorOrNull?.code case .unauthorized || .forbidden) {
      onRefused(); // Also after the person has left this page.
    }
    if (isClosed || request != _latest) {
      return;
    }
    emit(switch (result) {
      Ok(:final value) => HealthReady(value),
      Err(:final error) => HealthFailure(error),
    });
  }
}
