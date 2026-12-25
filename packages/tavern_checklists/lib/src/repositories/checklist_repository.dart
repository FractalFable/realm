import 'dart:async';

import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Reads and changes what staff have to do, and what is done.
abstract interface class ChecklistRepository {
  /// Fetches all checklists, and what is done in the rounds that can be open.
  Future<ApiResult<ChecklistsDto>> fetch();

  /// Fetches all checklists, and what was done on [day], as midnight UTC.
  Future<ApiResult<ChecklistsDto>> fetchDay(DateTime day);

  /// Ticks a task off, or takes that back.
  Future<ApiResult<void>> tick(TickTaskRequest request);

  /// Adds or changes a checklist.
  Future<ApiResult<void>> save(SaveChecklistRequest request);

  /// Removes the checklist with this [id], with all that was done.
  Future<ApiResult<void>> delete(String id);

  /// Says when to fetch again. The connection lasts as long as somebody
  /// listens.
  Stream<LiveSignal> listen();
}

/// Talks to the Tavern server.
final class ApiChecklistRepository implements ChecklistRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiChecklistRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<ChecklistsDto>> fetch() =>
      _api.call(getChecklists, const EmptyPayload());

  @override
  Future<ApiResult<ChecklistsDto>> fetchDay(DateTime day) =>
      _api.call(getChecklistDay, ChecklistDayRequest(day));

  @override
  Future<ApiResult<void>> tick(TickTaskRequest request) =>
      _api.call(tickTask, request);

  @override
  Future<ApiResult<void>> save(SaveChecklistRequest request) =>
      _api.call(saveChecklist, request);

  @override
  Future<ApiResult<void>> delete(String id) =>
      _api.call(deleteChecklist, ChecklistIdRequest(id));

  @override
  Stream<LiveSignal> listen() =>
      LiveConnection(config: _api.config, path: liveUpdatesPath).signals;
}

/// Keeps the checklists in memory. For tests and previews.
class FakeChecklistRepository implements ChecklistRepository {
  /// Creates a fake that starts with [checklists] and [ticks].
  FakeChecklistRepository({
    List<ChecklistDto> checklists = const [],
    List<ChecklistTickDto> ticks = const [],
    this.clock = DateTime.now,
  }) : checklists = [...checklists],
       ticks = [...ticks];

  /// The checklists now.
  final List<ChecklistDto> checklists;

  /// What is done now.
  final List<ChecklistTickDto> ticks;

  /// Says when something is done.
  final DateTime Function() clock;

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// How often everything was fetched.
  int fetches = 0;

  final StreamController<LiveSignal> _live = StreamController.broadcast();

  /// Whether somebody listens.
  bool get isListening => _live.hasListener;

  /// Sends [signal] to whoever listens.
  void say(LiveSignal signal) => _live.add(signal);

  /// Says that somebody else has changed something.
  void announce() => say(
    LiveReceived(
      LiveEvent(
        type: checklistsChangedEvent,
        eventId: 'changed',
        occurredAt: clock(),
      ),
    ),
  );

  /// Ends the connection.
  Future<void> close() => _live.close();

  Future<ApiResult<T>> _answer<T>(T Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? Ok(run()) : Err(error);
  }

  @override
  Future<ApiResult<ChecklistsDto>> fetch() {
    fetches++;
    return _answer(() => ChecklistsDto(checklists: checklists, ticks: ticks));
  }

  @override
  Future<ApiResult<ChecklistsDto>> fetchDay(DateTime day) => _answer(
    () => ChecklistsDto(
      checklists: checklists,
      ticks: [
        for (final tick in ticks)
          if (tick.day == day) tick,
      ],
    ),
  );

  @override
  Future<ApiResult<void>> tick(TickTaskRequest request) => _answer(() {
    final TickTaskRequest(:checklistId, :day, :startMinute, :task) = request;
    bool isSame(ChecklistTickDto tick) =>
        tick.checklistId == checklistId &&
        tick.day == day &&
        tick.startMinute == startMinute &&
        tick.task == task;
    if (!request.isDone) {
      ticks.removeWhere(isSame);
    } else if (!ticks.any(isSame)) {
      ticks.add(
        ChecklistTickDto(
          checklistId: checklistId,
          day: day,
          startMinute: startMinute,
          task: task,
          doneBy: 'Ana',
          doneAt: clock(),
        ),
      );
    }
  });

  @override
  Future<ApiResult<void>> save(SaveChecklistRequest request) => _answer(() {
    final index = checklists.indexWhere((list) => list.id == request.id);
    final saved = ChecklistDto(
      id: request.id ?? 'new ${checklists.length}',
      name: request.name,
      tasks: request.tasks,
      schedule: request.schedule,
      changedAt: clock(),
    );
    index < 0 ? checklists.add(saved) : checklists[index] = saved;
  });

  @override
  Future<ApiResult<void>> delete(String id) =>
      _answer(() => checklists.removeWhere((list) => list.id == id));

  @override
  Stream<LiveSignal> listen() => _live.stream;
}
