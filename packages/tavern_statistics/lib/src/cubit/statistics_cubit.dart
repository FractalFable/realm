import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/statistics_repository.dart';
import 'sales_export_cubit.dart';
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
  const StatisticsReady(super.period, this.statistics, {this.till});

  /// What was sold and paid.
  final SalesStatisticsDto statistics;

  /// What the venue's till sold, also without Tavern, or `null` if that could
  /// not be fetched.
  final TillStatisticsDto? till;

  @override
  bool operator ==(Object other) =>
      other is StatisticsReady &&
      other.period == period &&
      other.statistics == statistics &&
      other.till == till;

  @override
  int get hashCode => Object.hash(period, statistics, till);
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

  /// Creates a cubit that saves these statistics as files with [save].
  SalesExportCubit export({required SaveFile save}) =>
      SalesExportCubit(_repository, save: save, onRefused: onRefused);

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
      // Without the till, the rest is still of use.
      final (result, till) = await (
        _repository.fetch(period.dayStarts),
        _repository.fetchTill(period.days.first, period.days.last),
      ).wait;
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
          final before = switch (state) {
            // Of this period, because nobody has asked for another one since.
            StatisticsReady(:final till) => till,
            _ => null,
          };
          emit(
            StatisticsReady(period, value, till: till.valueOrNull ?? before),
          );
        case Err(:final error) when state is! StatisticsReady:
          emit(StatisticsFailure(period, error));
        case Err():
          break; // Better the last answer than none.
      }
      return result.errorOrNull ?? till.errorOrNull;
    }

    return _latestFetch = thisFetch = run();
  }
}
