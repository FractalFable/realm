import 'dart:io';

import 'app_storage.dart';
import 'file_app_storage.dart';

/// The storage of [app] on this device: files of the person who uses this
/// Windows computer. On other systems, only in memory.
AppStorage openAppStorage(String app) =>
    switch (Platform.environment['APPDATA']) {
      final folder? when Platform.isWindows => FileAppStorage(
        Directory('$folder/Realm/$app'),
      ),
      _ => MemoryAppStorage(),
    };
