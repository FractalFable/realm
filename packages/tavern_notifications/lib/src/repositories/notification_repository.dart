import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Tells the server which device to notify.
abstract interface class NotificationRepository {
  /// Fetches the key that a browser needs to subscribe.
  Future<ApiResult<PushKeyDto>> key();

  /// Notifies [device] until the person signs out.
  Future<ApiResult<EmptyPayload>> subscribe(PushSubscriptionDto device);

  /// Notifies this device no more.
  Future<ApiResult<EmptyPayload>> unsubscribe();
}

/// Talks to the Tavern server.
final class ApiNotificationRepository implements NotificationRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiNotificationRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<PushKeyDto>> key() =>
      _api.call(getPushKey, const EmptyPayload());

  @override
  Future<ApiResult<EmptyPayload>> subscribe(PushSubscriptionDto device) =>
      _api.call(subscribeToPush, device);

  @override
  Future<ApiResult<EmptyPayload>> unsubscribe() =>
      _api.call(unsubscribeFromPush, const EmptyPayload());
}

/// Remembers the device in memory. For tests and previews.
final class FakeNotificationRepository implements NotificationRepository {
  /// Creates a fake server with this [publicKey].
  FakeNotificationRepository({this.publicKey = 'server-key'});

  /// The server's key, or `null` if it cannot send notifications.
  String? publicKey;

  /// The device that gets notifications.
  PushSubscriptionDto? device;

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  Future<ApiResult<T>> _answer<T>(T Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? Ok(run()) : Err(error);
  }

  @override
  Future<ApiResult<PushKeyDto>> key() => _answer(() => PushKeyDto(publicKey));

  @override
  Future<ApiResult<EmptyPayload>> subscribe(PushSubscriptionDto device) =>
      _answer(() {
        this.device = device;
        return const EmptyPayload();
      });

  @override
  Future<ApiResult<EmptyPayload>> unsubscribe() => _answer(() {
    device = null;
    return const EmptyPayload();
  });
}
