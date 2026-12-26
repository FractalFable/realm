import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/postgres_venue_repository.dart';

/// Changes when the venue is open. The account `by` is who does it.
class OpeningHoursService(final PostgresVenueRepository _venue) {
  /// Changes the hours of a normal week.
  Future<ApiResult<void>> saveWeek(
    SaveWeeklyHoursRequest request, {
    required String by,
  }) async {
    await _venue.saveWeekly(request.weekly, by: by);
    return const Ok(null);
  }

  /// Changes the days with other hours, all of them or none.
  Future<ApiResult<void>> changeSpecialDays(
    ChangeSpecialDaysRequest request, {
    required String by,
  }) async {
    if (request.add.any((day) => day.note != null && !isMenuName(day.note!))) {
      return _refuse(.validationFailed, 'note', 'Check the note.');
    }
    return switch (await _venue.changeSpecialDays(
      remove: request.remove,
      add: request.add,
      by: by,
    )) {
      null => const Ok(null),
      .taken => _refuse(
        .conflict,
        'date',
        'There is already a special day on this date.',
      ),
      .overlap => _refuse(
        .conflict,
        'periods',
        'Two special days overlap at night.',
      ),
    };
  }

  static ApiResult<void> _refuse(
    ApiErrorCode code,
    String field,
    String message,
  ) => Err(
    ApiError(code: code, message: message, fieldErrors: {field: message}),
  );
}
