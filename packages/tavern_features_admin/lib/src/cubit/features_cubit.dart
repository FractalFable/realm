import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/feature_repository.dart';

/// What is known about the venue's features.
@immutable
sealed class FeaturesState {
  const FeaturesState();
}

/// The features are on their way.
final class FeaturesLoading extends FeaturesState {
  /// Creates a loading state.
  const FeaturesLoading();
}

/// The features could not be fetched.
final class FeaturesFailure extends FeaturesState {
  /// Creates a failure caused by [error].
  const FeaturesFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is FeaturesFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The features as the server knows them.
final class FeaturesReady extends FeaturesState {
  /// Creates a ready state for [features].
  const FeaturesReady(this.features, {this.changing});

  /// What is on, and what it needs.
  final FeaturesDto features;

  /// The change that is on its way, if any.
  final ChangeFeatureRequest? changing;

  @override
  bool operator ==(Object other) =>
      other is FeaturesReady &&
      other.features == features &&
      other.changing == changing;

  @override
  int get hashCode => Object.hash(features, changing);
}

/// Shows what the venue has turned on, and changes it on the server.
class FeaturesCubit extends Cubit<FeaturesState> {
  /// Creates a cubit that has not loaded anything yet; call [load].
  ///
  /// It calls [onChanged] after each change, and [onRefused] when the server no
  /// longer accepts this person: their session has ended, or they are no longer
  /// an admin.
  FeaturesCubit(
    this._repository, {
    required this.onChanged,
    required this.onRefused,
  }) : super(const FeaturesLoading());

  final FeatureRepository _repository;

  /// Called when something has, or may have, changed.
  final void Function() onChanged;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  int _latest = 0;
  StreamSubscription<void>? _changes;

  /// Whether something changed while this was busy.
  bool _isBehind = false;

  /// Follows what other admins change, until this is closed.
  void watch() =>
      _changes ??= _repository.changes().listen((_) => unawaited(_follow()));

  @override
  Future<void> close() async {
    await _changes?.cancel();
    await super.close();
  }

  /// Fetches the features. Does nothing while a change is on its way, which
  /// brings them too.
  Future<void> load() async {
    if (isClosed || _isChanging) {
      return;
    }
    emit(const FeaturesLoading());
    final request = ++_latest;
    final result = await _repository.fetch();
    if (isRefusal(result.errorOrNull)) {
      onRefused(); // Also after the person has left this page.
    }
    if (!isClosed && request == _latest) {
      emit(result.fold(onOk: FeaturesReady.new, onErr: FeaturesFailure.new));
      await _catchUp();
    }
  }

  bool get _isChanging => switch (state) {
    FeaturesReady(:final changing) => changing != null,
    _ => false,
  };

  /// Fetches the features again, while the page goes on showing those it has.
  Future<void> _follow() async {
    if (isClosed) {
      return;
    }
    if (state is! FeaturesReady || _isChanging) {
      _isBehind = true;
      return;
    }
    final request = ++_latest;
    final result = await _repository.fetch();
    if (isRefusal(result.errorOrNull)) {
      onRefused();
    }
    if (result.valueOrNull case final features?
        when !isClosed && request == _latest) {
      emit(FeaturesReady(features));
    }
  }

  Future<void> _catchUp() async {
    if (_isBehind) {
      _isBehind = false;
      await _follow();
    }
  }

  /// Turns something on or off. Returns why that failed, or `null`. Does nothing
  /// while another change is on its way.
  Future<ApiError?> change(ChangeFeatureRequest request) async {
    if (isClosed) {
      return null;
    }
    final FeaturesReady before;
    switch (state) {
      case final FeaturesReady ready when ready.changing == null:
        before = ready;
      case _:
        return null;
    }
    emit(FeaturesReady(before.features, changing: request));
    final thisRequest = ++_latest;
    final result = await _repository.change(request);
    final error = result.errorOrNull;
    if (isRefusal(error)) {
      onRefused(); // Also after the person has left this page.
      return error;
    }
    // Also after an error, because the server may have changed it all the same.
    onChanged();
    final now = error == null ? result : await _repository.fetch();
    if (isRefusal(now.errorOrNull)) {
      onRefused();
    }
    if (!isClosed && thisRequest == _latest) {
      emit(FeaturesReady(now.valueOrNull ?? before.features));
      unawaited(_catchUp());
    }
    return error;
  }
}

/// Whether the server no longer accepts this person.
bool isRefusal(ApiError? error) => switch (error?.code) {
  .unauthorized || .forbidden => true,
  _ => false,
};
