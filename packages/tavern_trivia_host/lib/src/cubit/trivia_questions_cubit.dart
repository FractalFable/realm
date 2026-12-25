import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/trivia_question_repository.dart';

/// What is known about the questions.
@immutable
sealed class TriviaQuestionsState {
  const TriviaQuestionsState();
}

/// The questions are on their way.
final class TriviaQuestionsLoading extends TriviaQuestionsState {
  /// Creates a loading state.
  const TriviaQuestionsLoading();
}

/// The questions could not be fetched.
final class TriviaQuestionsFailure extends TriviaQuestionsState {
  /// Creates a failure caused by [error].
  const TriviaQuestionsFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is TriviaQuestionsFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The questions as the server knows them.
final class TriviaQuestionsReady extends TriviaQuestionsState {
  /// Creates a ready state for [all].
  const TriviaQuestionsReady(this.all);

  /// The questions.
  final TriviaQuestionsDto all;

  @override
  bool operator ==(Object other) =>
      other is TriviaQuestionsReady && other.all == all;

  @override
  int get hashCode => all.hashCode;
}

/// Shows the questions, and changes them on the server.
class TriviaQuestionsCubit extends Cubit<TriviaQuestionsState> {
  /// Creates a cubit that has not loaded anything yet; call [load].
  ///
  /// It calls [onRefused] when the server no longer accepts this person: their
  /// session has ended, or they are no longer an admin.
  TriviaQuestionsCubit(this._repository, {required this.onRefused})
    : super(const TriviaQuestionsLoading());

  final TriviaQuestionRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  Future<ApiError?>? _latestFetch;

  /// Fetches the questions, and shows nothing until they are there.
  Future<void> load() async {
    if (isClosed) {
      return;
    }
    emit(const TriviaQuestionsLoading());
    await _refresh();
  }

  /// Fetches the questions, and keeps showing the last answer meanwhile, also
  /// if that fails. Then it returns the error.
  ///
  /// If called again meanwhile, only the last call counts, and all wait for it.
  Future<ApiError?> _refresh() {
    late final Future<ApiError?> thisFetch;
    Future<ApiError?> run() async {
      final result = await _repository.fetch();
      _reportRefusal(result);
      if (isClosed) {
        return null;
      }
      if (thisFetch != _latestFetch) {
        return await _latestFetch;
      }
      switch (result) {
        case Ok(:final value):
          emit(TriviaQuestionsReady(value));
        case Err(:final error) when state is! TriviaQuestionsReady:
          emit(TriviaQuestionsFailure(error));
        case Err():
          break; // Better the last answer than none.
      }
      return result.errorOrNull;
    }

    return _latestFetch = thisFetch = run();
  }

  /// Adds or changes a question.
  Future<ApiResult<void>> save(SaveTriviaQuestionRequest request) =>
      _change(_repository.save(request));

  /// Removes a question.
  Future<ApiResult<void>> delete(String id) => _change(_repository.delete(id));

  /// Waits for [change], and then fetches the questions.
  ///
  /// If that fetch fails, the last answer does not stay, because the change is
  /// not in it.
  Future<ApiResult<void>> _change(Future<ApiResult<void>> change) async {
    final result = await change;
    if (_reportRefusal(result) || isClosed) {
      return result;
    }
    // Also after an error: the questions may be out of date, and that is why.
    final error = await _refresh();
    if (error != null && result.isOk && !isClosed) {
      emit(TriviaQuestionsFailure(error));
    }
    return result;
  }

  bool _reportRefusal(ApiResult<Object?> result) {
    final isRefused = isRefusal(result.errorOrNull);
    if (isRefused) {
      onRefused(); // Also after the person has left this section.
    }
    return isRefused;
  }
}

/// Whether [error] is about who asks. The app itself deals with those.
bool isRefusal(ApiError? error) => switch (error?.code) {
  .unauthorized || .forbidden => true,
  _ => false,
};
