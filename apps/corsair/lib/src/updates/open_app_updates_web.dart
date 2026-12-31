import 'dart:async';
import 'dart:js_interop';

import 'package:realm_installed_app/realm_installed_app.dart';
import 'package:web/web.dart';

import 'app_updates.dart';

/// What updates the app. There is no installed app in a browser.
AppUpdates? openAppUpdates(InstalledApp? _) => _PageUpdates();

/// `web/offline_worker.js` gets each new version, and a page that loads again
/// opens with it.
class _PageUpdates extends AppUpdates {
  /// Enough for all files on a slow line. A worker from before it took such
  /// questions never answers.
  static const _patience = Duration(minutes: 3);

  @override
  Future<bool> fetch() async {
    // Missing on a page without a secure connection.
    final workers = (window.navigator as _Navigator).serviceWorker;
    final worker = workers?.controller;
    // On the very first visit, the app comes from the server itself.
    if (worker == null) return false;
    final channel = MessageChannel();
    final answer = Completer<bool>();
    channel.port1.onmessage = ((MessageEvent event) {
      if (!answer.isCompleted) {
        answer.complete((event.data as JSBoolean?)?.toDart ?? false);
      }
    }).toJS;
    try {
      worker.postMessage('update'.toJS, [channel.port2].toJS);
      return await answer.future.timeout(_patience, onTimeout: () => false);
    } finally {
      channel.port1.close();
    }
  }

  @override
  Future<void> restart() async => window.location.reload();
}

extension type _Navigator._(JSObject _) implements JSObject {
  external ServiceWorkerContainer? get serviceWorker;
}
