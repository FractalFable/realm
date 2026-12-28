import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../repositories/result_repository.dart';
import 'results_state.dart';

/// Puts the results on the device and those on the server together.
class ResultsCubit extends Cubit<ResultsState> {
  /// Creates the cubit. Call [load] next. [reconnect] signs the player in again
  /// if the server could not be reached before.
  ResultsCubit(this._repository, {this.reconnect})
    : super(const ResultsLoading());

  final ResultRepository _repository;

  /// Called by [retry].
  final Future<void> Function()? reconnect;

  /// Goes up with each [load], so that answers from before are dropped.
  int _loads = 0;

  /// Loads the results. Those on the device are there at once.
  Future<void> load() async {
    final load = ++_loads;
    final onDevice = _newestFirst(_repository.onDevice());
    if (!_repository.isSignedIn) {
      emit(
        _repository.isServerGone
            ? ResultsIncomplete(
                onDevice,
                message: 'The server cannot be reached.',
              )
            : ResultsReady(onDevice, isSignedIn: false),
      );
      return;
    }
    emit(ResultsLoading(onDevice));
    final answer = await _repository.online();
    if (isClosed || load != _loads) {
      return;
    }
    emit(switch (answer) {
      Ok(:final value) => ResultsReady(
        _newestFirst([...onDevice, ...value]),
        isSignedIn: true,
      ),
      Err(:final error) => ResultsIncomplete(
        onDevice,
        message: error.code == .unauthorized
            ? 'Sign in again to see them.'
            : error.message,
      ),
    });
  }

  /// Tries again to get the online results.
  Future<void> retry() async {
    if (!_repository.isSignedIn && _repository.isServerGone) {
      final load = ++_loads;
      emit(ResultsLoading(state.results));
      await reconnect?.call();
      if (isClosed || load != _loads) {
        return;
      }
    }
    await load();
  }

  static List<PlayedResult> _newestFirst(List<PlayedResult> results) =>
      List.unmodifiable(
        <PlayedResult>[...results]
          ..sort((a, b) => b.startedAt.compareTo(a.startedAt)),
      );
}
