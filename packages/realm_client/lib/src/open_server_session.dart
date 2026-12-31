import 'dart:io';

import 'package:realm_core/realm_core.dart';

import 'app_storage.dart';
import 'common_roots.dart';
import 'device_session.dart';
import 'sealed_app_storage.dart';
import 'server_session.dart';

/// The session with the server named by [config]. On Windows it stays in
/// [storage], where only the same Windows user can read it. On a Mac it stays
/// there as it is, in a folder that nobody else can open: the keychain asks the
/// person again after each new build of an app that no developer has signed. On
/// other systems, it ends with the app.
ServerSession openServerSession(
  ClientEndpointConfig config,
  AppStorage storage,
) {
  if (Platform.isWindows) {
    trustCommonRoots();
  }
  return DeviceSession(config, switch (Platform.operatingSystem) {
    'windows' => SealedAppStorage(storage),
    'macos' => storage,
    _ => MemoryAppStorage(),
  });
}
