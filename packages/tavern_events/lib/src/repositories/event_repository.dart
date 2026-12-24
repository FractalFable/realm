import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Where the guest app gets events and photos.
abstract interface class EventRepository {
  /// Fetches what the venue has published.
  Future<ApiResult<EventsDto>> fetch();

  /// Where the photo with this [id] is.
  Uri photoUrl(String id, {bool isSmall = false});
}

/// Fetches events and photos from the Tavern server.
final class ApiEventRepository implements EventRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiEventRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<EventsDto>> fetch() =>
      _api.call(getEvents, const EmptyPayload());

  @override
  Uri photoUrl(String id, {bool isSmall = false}) =>
      _api.config.endpoint(photoPath(id, isSmall: isSmall));
}

/// Answers with [result]. For tests and previews.
final class FakeEventRepository implements EventRepository {
  /// Creates a fake. A venue without [result] has published nothing.
  FakeEventRepository([ApiResult<EventsDto>? result])
    : result = result ?? Ok(EventsDto(events: const [], galleries: const []));

  /// The next answer.
  ApiResult<EventsDto> result;

  @override
  Future<ApiResult<EventsDto>> fetch() async => result;

  @override
  Uri photoUrl(String id, {bool isSmall = false}) =>
      Uri(scheme: 'https', host: 'example.com', path: photoPath(id));
}
