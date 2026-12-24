import 'package:tavern_protocol/tavern_protocol.dart';

/// Whether a device can show notifications.
enum PushSupport {
  /// It can, if the person allows it.
  ready,

  /// The person, or their company, has blocked them in the browser.
  blocked,

  /// An iPhone or iPad, which can only once the app is on the Home Screen.
  needsInstall,

  /// This browser cannot.
  none,
}

/// The part of the browser that gets notifications while the app is closed.
abstract interface class PushDevice {
  /// Whether it can show notifications now.
  PushSupport get support;

  /// What the browser got from [subscribe] earlier, or `null` if it is off.
  /// Never asks the person anything.
  ///
  /// If the server has another [publicKey] since then, this subscribes again.
  Future<PushSubscriptionDto?> resume(String publicKey);

  /// Turns notifications on, or returns `null` if that did not work. The
  /// browser asks the person, so call this straight from their tap, before
  /// waiting for anything else.
  Future<PushSubscriptionDto?> subscribe(String publicKey);

  /// Turns notifications off.
  Future<void> unsubscribe();
}

/// A device for tests and previews.
final class FakePushDevice implements PushDevice {
  /// Creates a device where notifications are on if there is a [subscription].
  FakePushDevice({this.support = .ready, this.subscription});

  /// What [subscribe] returns if the person allows it.
  static const sample = PushSubscriptionDto(
    endpoint: 'sample-endpoint',
    p256dh: 'sample-key',
    auth: 'sample-secret',
  );

  @override
  PushSupport support;

  /// The subscription in the browser.
  PushSubscriptionDto? subscription;

  /// What becomes of [support] when the browser asks the person.
  PushSupport answer = .ready;

  /// Whether the browser fails for a reason of its own.
  bool isBroken = false;

  @override
  Future<PushSubscriptionDto?> resume(String publicKey) async => subscription;

  @override
  Future<PushSubscriptionDto?> subscribe(String publicKey) async {
    support = answer;
    return subscription = support == .ready && !isBroken ? sample : null;
  }

  @override
  Future<void> unsubscribe() async => subscription = null;
}
