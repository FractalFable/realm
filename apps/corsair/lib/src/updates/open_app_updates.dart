import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:realm_installed_app/realm_installed_app.dart';

import 'app_updates.dart';

/// What updates the app, or `null` where it cannot update itself: outside of a
/// page, only an [installed] app can.
AppUpdates? openAppUpdates(InstalledApp? installed) =>
    installed == null ? null : InstalledAppUpdates(installed);

/// The updates of the [_installed] app on Windows.
class InstalledAppUpdates(final InstalledApp _installed) extends AppUpdates {
  /// Its window would close and open again.
  @override
  bool get mayRestartUnasked => false;

  @override
  Future<bool> fetch() => _installed.update();

  @override
  Future<void> restart() async {
    if (await _installed.startAgain()) {
      await ServicesBinding.instance.exitApplication(AppExitType.required);
    }
  }
}
