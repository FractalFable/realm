import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Reads and changes the staff's shifts. The server lets only admins change
/// them.
abstract interface class ShiftRepository {
  /// Fetches the seven days from [firstDay].
  Future<ApiResult<ScheduleDto>> fetch(DateTime firstDay);

  /// Adds or changes a shift.
  Future<ApiResult<void>> save(SaveShiftRequest request);

  /// Removes a shift.
  Future<ApiResult<void>> delete(String id);

  /// Adds or changes a kind of shift.
  Future<ApiResult<void>> saveType(SaveShiftTypeRequest request);

  /// Removes a kind of shift. Shifts stay.
  Future<ApiResult<void>> deleteType(String id);
}

/// Talks to the Tavern server.
final class ApiShiftRepository implements ShiftRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiShiftRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<ScheduleDto>> fetch(DateTime firstDay) =>
      _api.call(getSchedule, ScheduleRequest(firstDay));

  @override
  Future<ApiResult<void>> save(SaveShiftRequest request) =>
      _api.call(saveShift, request);

  @override
  Future<ApiResult<void>> delete(String id) =>
      _api.call(deleteShift, ShiftIdRequest(id));

  @override
  Future<ApiResult<void>> saveType(SaveShiftTypeRequest request) =>
      _api.call(saveShiftType, request);

  @override
  Future<ApiResult<void>> deleteType(String id) =>
      _api.call(deleteShiftType, ShiftIdRequest(id));
}

/// Keeps shifts in memory. For tests and previews.
///
/// It neither sorts nor checks as the server does: put errors in [errors].
class FakeShiftRepository implements ShiftRepository {
  /// Creates a fake with [people], [types] and [shifts].
  FakeShiftRepository({
    this.people = const [],
    this.types = const [],
    this.shifts = const [],
  });

  /// Everyone on the schedule.
  List<ShiftPersonDto> people;

  /// The kinds of shift as they are now.
  List<ShiftTypeDto> types;

  /// The shifts of all weeks as they are now.
  List<ShiftDto> shifts;

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  int _added = 0;

  Future<ApiResult<T>> _answer<T>(T Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? Ok(run()) : Err(error);
  }

  @override
  Future<ApiResult<ScheduleDto>> fetch(DateTime firstDay) => _answer(
    () => ScheduleDto(
      firstDay: firstDay,
      people: people,
      types: types,
      shifts: [
        for (final shift in shifts)
          if (shift.day.difference(firstDay).inDays case >= 0 && < 7) shift,
      ],
    ),
  );

  @override
  Future<ApiResult<void>> save(SaveShiftRequest request) => _answer(() {
    final saved = ShiftDto(
      id: request.id ?? 'new-${++_added}',
      accountId: request.accountId,
      day: request.day,
      name: request.name,
      hours: request.hours,
    );
    shifts = [
      for (final shift in shifts)
        if (shift.id == request.id) saved else shift,
      if (request.id == null) saved,
    ];
  });

  @override
  Future<ApiResult<void>> delete(String id) => _answer(() {
    shifts = [
      for (final shift in shifts)
        if (shift.id != id) shift,
    ];
  });

  @override
  Future<ApiResult<void>> saveType(SaveShiftTypeRequest request) => _answer(() {
    final saved = ShiftTypeDto(
      id: request.id ?? 'new-${++_added}',
      name: request.name,
      hours: request.hours,
    );
    types = [
      for (final type in types)
        if (type.id == request.id) saved else type,
      if (request.id == null) saved,
    ];
  });

  @override
  Future<ApiResult<void>> deleteType(String id) => _answer(() {
    types = [
      for (final type in types)
        if (type.id != id) type,
    ];
  });
}
