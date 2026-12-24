import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/cash_report_repository.dart';

/// What is known about the cash.
@immutable
sealed class CashReportsState {
  const CashReportsState();
}

/// The first answer is on its way.
final class CashReportsLoading extends CashReportsState {
  /// Creates a loading state.
  const CashReportsLoading();

  @override
  bool operator ==(Object other) => other is CashReportsLoading;

  @override
  int get hashCode => 0;
}

/// Nothing could be fetched.
final class CashReportsFailure extends CashReportsState {
  /// Creates a failure caused by [error].
  const CashReportsFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is CashReportsFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The cash as the server knows it.
final class CashReportsReady extends CashReportsState {
  /// Creates a ready state.
  const CashReportsReady(this.open, this.past);

  /// The payments that no report covers yet.
  final OpenTakingsDto open;

  /// The reports that are fetched so far.
  final CashReportsDto past;

  @override
  bool operator ==(Object other) =>
      other is CashReportsReady && other.open == open && other.past == past;

  @override
  int get hashCode => Object.hash(open, past);
}

/// Shows what there is to count, and hands in reports.
class CashReportsCubit extends Cubit<CashReportsState> {
  /// Creates a cubit; call [load].
  ///
  /// It calls [onRefused] when the server no longer accepts this person.
  CashReportsCubit(this._repository, {required this.onRefused})
    : super(const CashReportsLoading());

  final CashReportRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  Future<ApiError?>? _latestFetch;

  /// Whether the payments that are shown may be in a report by now.
  bool _isStale = false;

  /// Fetches everything again, and shows nothing until it is there.
  Future<void> load() async {
    if (isClosed) {
      return;
    }
    emit(const CashReportsLoading());
    await refresh();
  }

  /// Fetches everything again and keeps showing the last answer meanwhile. If
  /// that fails, this returns the error, and the last answer stays, unless a
  /// count was sent since then: its payments must not be offered again.
  ///
  /// If called again meanwhile, only the last call counts, and all wait for it.
  Future<ApiError?> refresh() {
    late final Future<ApiError?> thisFetch;
    Future<ApiError?> run() async {
      // One after the other: a report that is new in between is then in the
      // list, and the server refuses to count its payments again.
      final open = await _repository.fetchOpen();
      final past = open.isOk ? await _repository.fetchReports() : null;
      final error = open.errorOrNull ?? past?.errorOrNull;
      _reportRefusal(error);
      if (isClosed) {
        return null;
      }
      if (thisFetch != _latestFetch) {
        return await _latestFetch;
      }
      if (error == null) {
        _isStale = false;
        emit(CashReportsReady(open.valueOrNull!, past!.valueOrNull!));
      } else if (_isStale || state is! CashReportsReady) {
        emit(CashReportsFailure(error));
      }
      return error;
    }

    return _latestFetch = thisFetch = run();
  }

  /// Adds older reports to those that are there.
  Future<ApiError?> loadMore() async {
    final before = state;
    if (before is! CashReportsReady || !before.past.hasMore) {
      return null;
    }
    final result = await _repository.fetchReports(
      before: before.past.reports.last.id,
    );
    _reportRefusal(result.errorOrNull);
    // After a refresh, the list starts again.
    if (result case Ok(:final value) when !isClosed && state == before) {
      emit(
        CashReportsReady(
          before.open,
          CashReportsDto(
            reports: [...before.past.reports, ...value.reports],
            hasMore: value.hasMore,
          ),
        ),
      );
    }
    return result.errorOrNull;
  }

  /// Hands in a count, and then fetches everything again.
  ///
  /// Also after an error, because the payments may have changed, or the report
  /// may be there although its answer got lost.
  Future<ApiResult<CashReportDto>> save(SaveCashReportRequest request) async {
    final result = await _repository.save(request);
    if (!_reportRefusal(result.errorOrNull) && !isClosed) {
      _isStale = true;
      await refresh();
    }
    return result;
  }

  bool _reportRefusal(ApiError? error) {
    final isRefused = switch (error?.code) {
      .unauthorized || .forbidden => true,
      _ => false,
    };
    if (isRefused) {
      onRefused(); // Also after the person has left this section.
    }
    return isRefused;
  }
}
