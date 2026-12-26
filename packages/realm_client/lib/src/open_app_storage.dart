import 'app_storage.dart';

/// The storage of [app] on this device. Outside a browser, only in memory.
AppStorage openAppStorage(String app) => MemoryAppStorage();
