import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/statistics_repository.dart';
import 'sales_period.dart';

/// What is known about the sales in [period].
@immutable
sealed class StatisticsState {
  const StatisticsState(this.period);

  /// The days that are shown.
  final SalesPeriod period;
}

/// The statistics are on their way.
final class StatisticsLoading extends StatisticsState {
  /// Creates a loading state for a period.
  const StatisticsLoading(super.period);

  @override
  bool operator ==(Object other) =>
      other is StatisticsLoading && other.period == period;

  @override
  int get hashCode => period.hashCode;
}

/// The statistics could not be fetched.
final class StatisticsFailure extends StatisticsState {
  /// Creates a failure caused by [error].
  const StatisticsFailure(super.period, this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is StatisticsFailure &&
      other.period == period &&
      other.error == error;

  @override
  int get hashCode => Object.hash(period, error);
}

/// The statistics as the server added them up.
final class StatisticsReady extends StatisticsState {
  /// Creates a ready state for [statistics].
  const StatisticsReady(super.period, this.statistics);

  /// What was sold and paid.
  final SalesStatisticsDto statistics;

  @override
  bool operator ==(Object other) =>
      other is StatisticsReady &&
      other.period == period &&
      other.statistics == statistics;

  @override
  int get hashCode => Object.hash(period, statistics);
}

/// Shows how much the venue sold in one period at a time.
class StatisticsCubit extends Cubit<StatisticsState> {
  /// Creates a cubit for the week that [now] is in; call [load].
  ///
  /// It calls [onRefused] when the server no longer accepts this person: their
  /// session has ended, or they are no longer an admin.
  StatisticsCubit(
    this._repository, {
    required DateTime now,
    required this.onRefused,
  }) : super(StatisticsLoading(SalesPeriod(.week, SalesPeriod.dayOf(now))));

  final StatisticsRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  Future<ApiError?>? _latestFetch;

  /// Fetches the statistics again, and shows nothing until they are there.
  Future<void> load() => show(state.period);

  /// Shows [period].
  Future<void> show(SalesPeriod period) async {
    if (isClosed) {
      return;
    }
    emit(StatisticsLoading(period));
    await refresh();
  }

  /// Fetches the statistics again and keeps showing the last answer meanwhile.
  /// If that fails, it stays, and this returns the error.
  ///
  /// If called again meanwhile, only the last call counts, and all wait for it.
  Future<ApiError?> refresh() {
    late final Future<ApiError?> thisFetch;
    Future<ApiError?> run() async {
      final period = state.period;
      final result = await _repository.fetch(period.dayStarts);
      if (result.errorOrNull?.code case .unauthorized || .forbidden) {
        onRefused(); // Also after the person has left this section.
      }
      if (isClosed) {
        return null;
      }
      if (thisFetch != _latestFetch) {
        return await _latestFetch;
      }
      switch (result) {
        case Ok(:final value):
          emit(StatisticsReady(period, value));
        case Err(:final error) when state is! StatisticsReady:
          emit(StatisticsFailure(period, error));
        case Err():
          break; // Better the last answer than none.
      }
      return result.errorOrNull;
    }

    return _latestFetch = thisFetch = run();
  }
}
