import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Reads what staff did. The server lets only admins do that.
abstract interface class ActivityRepository {
  /// Fetches the part of the log that [request] asks for.
  Future<ApiResult<ActivityLogDto>> fetch(ActivityLogRequest request);
}

/// Talks to the Tavern server.
final class ApiActivityRepository implements ActivityRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiActivityRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<ActivityLogDto>> fetch(ActivityLogRequest request) =>
      _api.call(getActivityLog, request);
}

/// Answers from memory. For tests and previews.
class FakeActivityRepository implements ActivityRepository {
  /// Creates a fake with [entries], the newest first.
  FakeActivityRepository({
    this.entries = const [],
    this.people = const [],
    this.pageSize = 50,
  });

  /// Everything that anybody did.
  List<ActivityDto> entries;

  /// Everybody who works here. Entries are theirs by name.
  List<ActivityPersonDto> people;

  /// How many entries one answer has at most.
  final int pageSize;

  /// What was asked for.
  final List<ActivityLogRequest> requests = [];

  /// The errors for the next calls.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  @override
  Future<ApiResult<ActivityLogDto>> fetch(ActivityLogRequest request) async {
    requests.add(request);
    final error = errors.isEmpty ? null : errors.removeAt(0);
    final ActivityLogRequest(:group, :accountId, :after) = request;
    final name = people
        .where((person) => person.accountId == accountId)
        .firstOrNull
        ?.name;
    final found = [
      for (final entry in entries)
        if ((group == null || entry.kind.group == group) &&
            (accountId == null || entry.by == name))
          entry,
    ];
    final start = after == null
        ? 0
        : found.indexWhere((entry) => entry.id == after) + 1;
    final page = found.skip(start).take(pageSize).toList();
    final answer = ActivityLogDto(
      entries: page,
      next: start + page.length < found.length ? page.last.id : null,
      people: people,
    );
    await delay;
    return error == null ? Ok(answer) : Err(error);
  }
}
