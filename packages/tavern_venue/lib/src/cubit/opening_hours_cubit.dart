import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/venue_repository.dart';

/// What is known about when the venue is open.
@immutable
sealed class OpeningHoursState {
  const OpeningHoursState();
}

/// The hours are on their way.
final class OpeningHoursLoading extends OpeningHoursState {
  /// Creates a loading state.
  const OpeningHoursLoading();
}

/// The hours could not be fetched.
final class OpeningHoursFailure extends OpeningHoursState {
  /// Creates a failure caused by [error].
  const OpeningHoursFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is OpeningHoursFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The hours are known, though the venue may not have entered any.
final class OpeningHoursReady extends OpeningHoursState {
  /// Creates a ready state for [hours].
  const OpeningHoursReady(this.hours);

  /// The hours from the server.
  final OpeningHoursDto hours;

  @override
  bool operator ==(Object other) =>
      other is OpeningHoursReady && other.hours == hours;

  @override
  int get hashCode => hours.hashCode;
}

/// Loads the venue's opening hours.
class OpeningHoursCubit extends Cubit<OpeningHoursState> {
  /// Creates a cubit that has not loaded anything yet; call [load].
  OpeningHoursCubit(this._repository) : super(const OpeningHoursLoading());

  final VenueRepository _repository;

  /// Fetches the hours once.
  Future<void> load() async {
    final result = await _repository.fetchOpeningHours();
    if (isClosed) {
      return;
    }
    emit(
      result.fold(onOk: OpeningHoursReady.new, onErr: OpeningHoursFailure.new),
    );
  }
}
