import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/venue_clock.dart';
import '../repositories/checklist_repository.dart';

/// Keeps what staff have to do again and again, and what is done.
class ChecklistService(
  final ChecklistRepository _checklists, {

  /// Called after every change is stored, such as to tell the staff's screens.
  final void Function()? _onChanged,

  /// Called with the names of checklists that have just become late.
  final void Function(List<String> names)? _onLate,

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
  /// The venue may not have said in which time zone it is. So the server only
  /// refuses rounds that are not open anywhere, and the app offers the right one.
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

  /// Tells staff, once, about each round that has ended with something left to
  /// do. The venue's clock shows [now].
  Future<void> tellLate(VenueTime now) async {
    final ChecklistsDto(:checklists, :ticks) = await _checklists.load();
    final done = {
      for (final tick in ticks)
        (tick.checklistId, tick.day, tick.startMinute, tick.task),
    };
    final late = <(String, ChecklistRound)>[];
    for (final ChecklistDto(:id, :tasks, :schedule, :changedAt) in checklists) {
      // Nobody could have done it if the checklist was not there yet.
      final changedHere = now.local.subtract(now.moment.difference(changedAt));
      for (final round in schedule.justEndedAt(now.local)) {
        if (round.endsAt.isAfter(changedHere) &&
            !tasks.every(
              (task) => done.contains((id, round.day, round.startMinute, task)),
            )) {
          late.add((id, round));
        }
      }
    }
    if (late.isEmpty) {
      return;
    }
    final isNew = await _checklists.noteLate(late);
    if (isNew.isNotEmpty) {
      _onLate?.call([
        for (final ChecklistDto(:id, :name) in checklists)
          if (isNew.contains(id)) name,
      ]);
    }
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
