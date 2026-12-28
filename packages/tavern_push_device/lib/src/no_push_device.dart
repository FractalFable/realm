import 'package:tavern_protocol/tavern_protocol.dart';

import 'push_device.dart';

/// Only a browser gets notifications, and this is none.
final class BrowserPushDevice implements PushDevice {
  /// Creates a device that never gets any.
  const BrowserPushDevice({required this.worker});

  /// Where the script is that shows notifications.
  final String worker;

  @override
  PushSupport get support => .none;

  @override
  Future<PushSubscriptionDto?> resume(String publicKey) async => null;

  @override
  Future<PushSubscriptionDto?> subscribe(String publicKey) async => null;

  @override
  Future<void> unsubscribe() async {}
}
