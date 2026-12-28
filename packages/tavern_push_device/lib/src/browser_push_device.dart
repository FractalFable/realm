import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:web/web.dart';

import 'push_device.dart';

/// The browser that the app runs in.
final class BrowserPushDevice implements PushDevice {
  /// Creates the device.
  const BrowserPushDevice({required this.worker});

  /// Where the script is that shows notifications, next to the app's page.
  final String worker;

  @override
  PushSupport get support {
    final canPush =
        window.isSecureContext &&
        window.navigator.has('serviceWorker') &&
        globalContext.has('PushManager') &&
        globalContext.has('Notification');
    if (canPush) {
      return Notification.permission == 'denied' ? .blocked : .ready;
    }
    return window.isSecureContext && _isAppleMobile ? .needsInstall : .none;
  }

  /// An iPad says that it is a Mac, but no Mac has a touch screen.
  static bool get _isAppleMobile {
    final browser = window.navigator.userAgent;
    return browser.contains('iPhone') ||
        browser.contains('iPad') ||
        (browser.contains('Macintosh') && window.navigator.maxTouchPoints > 1);
  }

  @override
  Future<PushSubscriptionDto?> resume(String publicKey) => _try(() async {
    if (support != .ready || Notification.permission != 'granted') {
      return null;
    }
    final registration = await _registration;
    final known = await registration?.pushManager.getSubscription().toDart;
    if (registration == null || known == null) {
      return null;
    }
    final key = known.options.applicationServerKey?.toDart.asUint8List();
    if (key != null && _encode(key) == publicKey) {
      return _describe(known);
    }
    await known.unsubscribe().toDart;
    return await _subscribe(registration, publicKey);
  });

  @override
  Future<PushSubscriptionDto?> subscribe(String publicKey) => _try(() async {
    if (support != .ready) {
      return null;
    }
    // First, because Safari asks only right after a tap.
    final answer = await Notification.requestPermission().toDart;
    if (answer.toDart != 'granted') {
      return null;
    }
    final registration = await window.navigator.serviceWorker
        .register(worker.toJS)
        .toDart;
    // Not `ready`, which can be the guest app's worker in the staff app.
    for (var waits = 0; registration.active == null; waits++) {
      if (waits == 100) {
        return null;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    // One with another key would be in the way.
    final old = await registration.pushManager.getSubscription().toDart;
    await old?.unsubscribe().toDart;
    return await _subscribe(registration, publicKey);
  });

  @override
  Future<void> unsubscribe() async {
    await _try(() async {
      final manager = (await _registration)?.pushManager;
      final known = await manager?.getSubscription().toDart;
      await known?.unsubscribe().toDart;
      return null;
    });
  }

  /// The worker of this app. The browser also offers the one of the guest app to
  /// the staff app, because that is at an address below it.
  static Future<ServiceWorkerRegistration?> get _registration async {
    final found = await window.navigator.serviceWorker.getRegistration().toDart;
    final own = Uri.parse(document.baseURI).resolve('.').toString();
    return found?.scope == own ? found : null;
  }

  static Future<PushSubscriptionDto?> _subscribe(
    ServiceWorkerRegistration registration,
    String publicKey,
  ) async => _describe(
    await registration.pushManager
        .subscribe(
          PushSubscriptionOptionsInit(
            userVisibleOnly: true,
            applicationServerKey: publicKey.toJS,
          ),
        )
        .toDart,
  );

  static PushSubscriptionDto? _describe(PushSubscription subscription) {
    final p256dh = subscription.getKey('p256dh');
    final auth = subscription.getKey('auth');
    return p256dh == null || auth == null
        ? null
        : PushSubscriptionDto(
            endpoint: subscription.endpoint,
            p256dh: _encode(p256dh.toDart.asUint8List()),
            auth: _encode(auth.toDart.asUint8List()),
          );
  }

  static String _encode(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  /// The browser refuses for many reasons, such as a private window or a push
  /// service that it cannot reach. All of them mean that it did not work.
  static Future<PushSubscriptionDto?> _try(
    Future<PushSubscriptionDto?> Function() run,
  ) async {
    try {
      return await run();
      // JavaScript can throw anything.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }
}
