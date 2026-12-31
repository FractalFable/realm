import 'package:corsair/src/updates/open_app_updates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_installed_app/realm_installed_app.dart';

class _Installed implements InstalledApp {
  bool hasLauncher = true;
  int starts = 0;

  @override
  Uri? get server => null;

  @override
  Future<void> hasStarted() async {}

  @override
  Future<bool> update() async => true;

  @override
  Future<bool> startAgain() async {
    starts++;
    return hasLauncher;
  }
}

void main() {
  test('an app that nobody installed has no updates', () {
    expect(openAppUpdates(null), isNull);
  });

  testWidgets('a restart ends the app only if another one starts', (
    tester,
  ) async {
    final installed = _Installed()..hasLauncher = false;
    final updates = openAppUpdates(installed)!;
    addTearDown(updates.dispose);
    expect(updates.mayRestartUnasked, isFalse);
    await updates.check();
    expect(updates.isReady, isTrue);
    await updates.restart();
    expect(installed.starts, 1);
    installed.hasLauncher = true;
    // How tests see that the app ends.
    await expectLater(updates.restart(), throwsFlutterError);
    expect(installed.starts, 2);
  });
}
