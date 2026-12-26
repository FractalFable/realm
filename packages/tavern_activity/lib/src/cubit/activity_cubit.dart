import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/activity_repository.dart';

/// What the log is narrowed down to. `null` is everything, or everyone.
typedef ActivityFilter = ({ActivityGroup? group, String? accountId});

/// What is known about the activity that [filter] asks for.
@immutable
sealed class ActivityState {
  const ActivityState(this.filter, this.people);

  /// What the admin wants to see.
  final ActivityFilter filter;

  /// Everybody whom the admin can pick. Empty until the first answer.
  final List<ActivityPersonDto> people;
}

/// The log is on its way.
final class ActivityLoading extends ActivityState {
  /// Creates a loading state.
  const ActivityLoading(super.filter, super.people);

  @override
  bool operator ==(Object other) =>
      other is ActivityLoading &&
      other.filter == filter &&
      other.people == people;

  @override
  int get hashCode => Object.hash(filter, people);
}

/// The log could not be fetched.
final class ActivityFailure extends ActivityState {
  /// Creates a failure caused by [error].
  const ActivityFailure(super.filter, super.people, this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is ActivityFailure &&
      other.filter == filter &&
      other.people == people &&
      other.error == error;

  @override
  int get hashCode => Object.hash(filter, people, error);
}

/// The log, or its newest part.
final class ActivityReady extends ActivityState {
  /// Creates a ready state.
  const ActivityReady(
    super.filter,
    super.people,
    this.entries, {
    required this.next,
    this.isLoadingMore = false,
  });

  /// What people did, the newest first.
  final List<ActivityDto> entries;

  /// Where older ones start, or `null` if these are all.
  final String? next;

  /// Whether older ones are on their way.
  final bool isLoadingMore;

  @override
  bool operator ==(Object other) =>
      other is ActivityReady &&
      other.filter == filter &&
      other.people == people &&
      other.entries == entries &&
      other.next == next &&
      other.isLoadingMore == isLoadingMore;

  @override
  int get hashCode => Object.hash(filter, people, entries, next, isLoadingMore);
}

/// Shows what staff did, the newest first.
class ActivityCubit extends Cubit<ActivityState> {
  /// Creates a cubit for everything that everyone did; call [load].
  ///
  /// It calls [onRefused] when the server no longer accepts this person: their
  /// session has ended, or they are no longer an admin.
  ActivityCubit(this._repository, {required this.onRefused})
    : super(const ActivityLoading((group: null, accountId: null), []));

  final ActivityRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  /// Counts the fetches, because only the answer to the last one counts.
  int _fetches = 0;

  /// Whether the newest part is on its way. Older ones have to wait for it, or
  /// they would go after entries that are out of date.
  bool _isRefreshing = false;

  /// Fetches the newest part again, and shows nothing until it is there.
  Future<void> load() => show(state.filter);

  /// Shows only what [filter] asks for.
  Future<void> show(ActivityFilter filter) async {
    if (isClosed) {
      return;
    }
    emit(ActivityLoading(filter, state.people));
    await refresh();
  }

  /// Fetches the newest part again, and keeps showing what is there meanwhile.
  /// If that fails, it stays, and this returns the error.
  Future<ApiError?> refresh() => _fetch(after: null);

  /// Fetches what is older than the last entry. If that fails, this returns the
  /// error. It does nothing while anything else is on its way.
  Future<ApiError?> loadMore() async => switch (state) {
    ActivityReady(:final next?, isLoadingMore: false) when !_isRefreshing =>
      await _fetch(after: next),
    _ => null,
  };

  Future<ApiError?> _fetch({required String? after}) async {
    if (isClosed) {
      return null;
    }
    final fetch = ++_fetches;
    _isRefreshing = after == null;
    final filter = state.filter;
    if (state case final ActivityReady ready) {
      _emitReady(ready, isLoadingMore: after != null);
    }
    final result = await _repository.fetch(
      ActivityLogRequest(
        group: filter.group,
        accountId: filter.accountId,
        after: after,
      ),
    );
    if (result.errorOrNull?.code case .unauthorized || .forbidden) {
      onRefused(); // Also after the person has left this section.
    }
    if (isClosed || fetch != _fetches) {
      return null;
    }
    _isRefreshing = false;
    switch ((result, state)) {
      case (Ok(:final value), final before):
        emit(
          ActivityReady(filter, value.people, [
            if (after != null && before is ActivityReady) ...before.entries,
            ...value.entries,
          ], next: value.next),
        );
      case (Err(), final ActivityReady ready):
        _emitReady(ready, isLoadingMore: false); // Better than nothing.
      case (Err(:final error), _):
        emit(ActivityFailure(filter, state.people, error));
    }
    return result.errorOrNull;
  }

  void _emitReady(ActivityReady ready, {required bool isLoadingMore}) => emit(
    ActivityReady(
      ready.filter,
      ready.people,
      ready.entries,
      next: ready.next,
      isLoadingMore: isLoadingMore,
    ),
  );
}
