import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/checklist_repository.dart';

/// Keeps what staff have to do again and again, and what is done.
class ChecklistService(
  final ChecklistRepository _checklists, {

  /// Called after every change is stored, such as to tell the staff's screens.
  final void Function()? _onChanged,

  /// What time it is. For tests.
  final DateTime Function() _clock = DateTime.now,
}) {
  /// All checklists, and what is done in the rounds that can still be open.
  Future<ChecklistsDto> load() => _checklists.load();

  /// All checklists, and what was done on one day.
  Future<ChecklistsDto> loadDay(ChecklistDayRequest request) =>
      _checklists.load(day: request.day);

  /// Ticks a task off for [accountId], or takes that back. If somebody was
  /// faster, their name stays.
  ///
  /// The server does not know the venue's time zone. So it only refuses rounds
  /// that are not open anywhere, and the app offers the right one.
  Future<ApiResult<void>> tick(
    TickTaskRequest request, {
    required String accountId,
  }) async {
    final result = await _checklists.tick(
      request,
      accountId: accountId,
      isOpen: (schedule, round) => schedule.canBeOpenAt(round, _clock()),
    );
    if (result.valueOrNull ?? false) {
      _onChanged?.call();
    }
    return result;
  }

  /// Adds or changes a checklist.
  Future<ApiResult<void>> save(SaveChecklistRequest request) async {
    final name = normalizeChecklistName(request.name);
    final tasks = normalizeChecklistTasks(request.tasks);
    if (name == null || tasks == null) {
      final errors = {
        if (name == null) 'name': 'invalid',
        if (tasks == null) 'tasks': 'invalid',
      };
      return Err(
        ApiError(
          code: .validationFailed,
          message: 'Check ${errors.keys.join(', ')}.',
          fieldErrors: errors,
        ),
      );
    }
    return _announced(
      await _checklists.save(
        SaveChecklistRequest(
          id: request.id,
          name: name,
          tasks: tasks,
          schedule: request.schedule,
        ),
      ),
    );
  }

  /// Removes a checklist, with all that was done.
  Future<ApiResult<void>> delete(String id) async =>
      _announced(await _checklists.delete(id));

  /// Tells the others, if [result] is not an error.
  ApiResult<void> _announced(ApiResult<void> result) {
    if (result.isOk) {
      _onChanged?.call();
    }
    return result;
  }
}
