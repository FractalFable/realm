import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../files/accountant_files.dart';
import '../repositories/statistics_repository.dart';

/// What an accountant can get as a file.
enum ExportKind {
  /// Sales, payments, and refunds of each day.
  days,

  /// How much of each item was sold.
  items,

  /// What staff counted.
  cashReports,
}

/// How far the last download is.
@immutable
sealed class SalesExportState {
  const SalesExportState();
}

/// Nobody has asked for a file yet.
final class ExportIdle extends SalesExportState {
  /// Creates an idle state.
  const ExportIdle();
}

/// A file is on its way.
final class ExportLoading extends SalesExportState {
  /// Creates a loading state for [kind].
  const ExportLoading(this.kind);

  /// Which file.
  final ExportKind kind;

  @override
  bool operator ==(Object other) =>
      other is ExportLoading && other.kind == kind;

  @override
  int get hashCode => kind.hashCode;
}

/// The device has the file.
final class ExportSaved extends SalesExportState {
  /// Creates a state for the file [name].
  const ExportSaved(this.name);

  /// What the file is called.
  final String name;

  @override
  bool operator ==(Object other) => other is ExportSaved && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

/// There was nothing to put into the file, so there is none.
final class ExportEmpty extends SalesExportState {
  /// Creates an empty state.
  const ExportEmpty();
}

/// This device does not take files.
final class ExportNotSaved extends SalesExportState {
  /// Creates a state for a file that got lost.
  const ExportNotSaved();
}

/// The numbers could not be fetched.
final class ExportFailure extends SalesExportState {
  /// Creates a failure caused by [error].
  const ExportFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is ExportFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// Saves a text as a file, or returns `false` if the device cannot.
typedef SaveFile = bool Function({
  required String name,
  required String text,
  required String type,
});

/// Fetches numbers for the accountant and saves them as files.
class SalesExportCubit extends Cubit<SalesExportState> {
  /// Creates a cubit. It calls [onRefused] when the server no longer accepts
  /// this person.
  SalesExportCubit(
    this._repository, {
    required this.save,
    required this.onRefused,
  }) : super(const ExportIdle());

  final StatisticsRepository _repository;

  /// Gives the file to the person.
  final SaveFile save;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  /// Fetches the numbers for [kind] and saves them as [files] writes them. Does
  /// nothing while another file is on its way.
  Future<void> download(ExportKind kind, AccountantFiles files) async {
    if (isClosed || state is ExportLoading) {
      return;
    }
    emit(ExportLoading(kind));
    final dayStarts = files.period.dayStarts;
    final result = switch (kind) {
      .days => _write(
        await _repository.fetchExport(dayStarts),
        files.salesByDay,
      ),
      .items => _write(
        await _repository.fetchExport(dayStarts),
        files.itemsSold,
      ),
      .cashReports => _write(
        await _repository.fetchCashReports(dayStarts),
        files.cashReports,
      ),
    };
    if (result.errorOrNull?.code case .unauthorized || .forbidden) {
      onRefused(); // Also after the person has closed the dialog.
    }
    if (isClosed) {
      return; // Nobody waits for the file any more.
    }
    final name = files.nameOf(kind);
    emit(switch (result) {
      Err(:final error) => ExportFailure(error),
      Ok(value: null) => const ExportEmpty(),
      Ok(value: final text?) =>
        save(name: name, text: text, type: 'text/csv')
            ? ExportSaved(name)
            : const ExportNotSaved(),
    });
  }

  static ApiResult<String?> _write<T>(
    ApiResult<T> result,
    String? Function(T value) write,
  ) => switch (result) {
    Ok(:final value) => Ok(write(value)),
    Err(:final error) => Err(error),
  };
}
