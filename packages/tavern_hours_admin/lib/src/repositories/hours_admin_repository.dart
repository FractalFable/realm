import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart' as api;

/// Reads and changes when the venue is open. The server lets only admins change
/// it.
abstract interface class HoursAdminRepository {
  /// Fetches the hours as everybody sees them now.
  Future<ApiResult<api.OpeningHoursDto>> fetch();

  /// Changes the hours of a normal week.
  Future<ApiResult<void>> saveWeek(api.SaveWeeklyHoursRequest request);

  /// Changes the days with other hours.
  Future<ApiResult<void>> changeSpecialDays(
    api.ChangeSpecialDaysRequest request,
  );
}

/// Talks to the Tavern server.
final class ApiHoursAdminRepository implements HoursAdminRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiHoursAdminRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<api.OpeningHoursDto>> fetch() =>
      _api.call(api.getOpeningHours, const EmptyPayload());

  @override
  Future<ApiResult<void>> saveWeek(api.SaveWeeklyHoursRequest request) =>
      _api.call(api.saveWeeklyHours, request);

  @override
  Future<ApiResult<void>> changeSpecialDays(
    api.ChangeSpecialDaysRequest request,
  ) => _api.call(api.changeSpecialDays, request);
}

/// Keeps the hours in memory. For tests and previews.
class FakeHoursAdminRepository implements HoursAdminRepository {
  /// Creates a fake that starts with [hours].
  FakeHoursAdminRepository(this.hours);

  /// The hours now.
  api.OpeningHoursDto hours;

  /// The errors for the next calls.
  final List<ApiError> errors = [];

  @override
  Future<ApiResult<api.OpeningHoursDto>> fetch() => _answer(() => hours);

  @override
  Future<ApiResult<void>> saveWeek(api.SaveWeeklyHoursRequest request) =>
      _answer(() => hours = hours.copyWith(weekly: request.weekly));

  @override
  Future<ApiResult<void>> changeSpecialDays(
    api.ChangeSpecialDaysRequest request,
  ) => _answer(
    () => hours = hours.copyWith(
      specialDays: [
        for (final day in hours.specialDays)
          if (!request.remove.contains(day.date)) day,
        ...request.add,
      ],
    ),
  );

  Future<ApiResult<T>> _answer<T>(T Function() change) async =>
      errors.isEmpty ? Ok(change()) : Err(errors.removeAt(0));
}
