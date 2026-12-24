import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../repositories/recipe_repository.dart';

/// What is known about the recipes.
@immutable
sealed class RecipesState {
  const RecipesState();
}

/// The recipes are on their way.
final class RecipesLoading extends RecipesState {
  /// Creates a loading state.
  const RecipesLoading();
}

/// The recipes could not be fetched.
final class RecipesFailure extends RecipesState {
  /// Creates a failure caused by [error].
  const RecipesFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is RecipesFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The recipes as the server knows them.
final class RecipesReady extends RecipesState {
  /// Creates a ready state for [book].
  const RecipesReady(this.book);

  /// The recipes, and the menu.
  final RecipeBook book;

  @override
  bool operator ==(Object other) => other is RecipesReady && other.book == book;

  @override
  int get hashCode => book.hashCode;
}

/// Shows the recipes, and changes them on the server.
class RecipesCubit extends Cubit<RecipesState> {
  /// Creates a cubit that has not loaded anything yet; call [load].
  ///
  /// It calls [onRefused] when the server no longer accepts this person: their
  /// session has ended, or they are no longer an admin.
  RecipesCubit(this._repository, {required this.onRefused})
    : super(const RecipesLoading());

  final RecipeRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  Future<ApiError?>? _latestFetch;

  /// Fetches the recipes, and shows nothing until they are there.
  Future<void> load() async {
    if (isClosed) {
      return;
    }
    emit(const RecipesLoading());
    await refresh();
  }

  /// Fetches the recipes again and keeps showing the last answer meanwhile. If
  /// that fails, it stays, and this returns the error.
  ///
  /// If called again meanwhile, only the last call counts, and all wait for it.
  Future<ApiError?> refresh() {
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
          emit(RecipesReady(value));
        case Err(:final error) when state is! RecipesReady:
          emit(RecipesFailure(error));
        case Err():
          break; // Better the last answer than none.
      }
      return result.errorOrNull;
    }

    return _latestFetch = thisFetch = run();
  }

  /// Makes a change with [send], and then fetches the recipes.
  ///
  /// If that fetch fails, the last answer does not stay, because the change is
  /// not in it.
  Future<ApiResult<void>> change(
    Future<ApiResult<void>> Function(RecipeRepository repository) send,
  ) async {
    final result = await send(_repository);
    if (_reportRefusal(result) || isClosed) {
      return result;
    }
    // Also after an error: the recipes may be out of date, and that is why.
    final error = await refresh();
    if (error != null && result.isOk && !isClosed) {
      emit(RecipesFailure(error));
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
