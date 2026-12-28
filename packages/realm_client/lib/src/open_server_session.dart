import 'dart:io';

import 'package:realm_core/realm_core.dart';

import 'app_storage.dart';
import 'common_roots.dart';
import 'device_session.dart';
import 'sealed_app_storage.dart';
import 'server_session.dart';

/// The session with the server named by [config]. On Windows it stays in
/// [storage], where only the same Windows user can read it. On other systems,
/// it ends with the app.
ServerSession openServerSession(
  ClientEndpointConfig config,
  AppStorage storage,
) {
  if (Platform.isWindows) {
    trustCommonRoots();
  }
  return DeviceSession(
    config,
    Platform.isWindows ? SealedAppStorage(storage) : MemoryAppStorage(),
  );
}
