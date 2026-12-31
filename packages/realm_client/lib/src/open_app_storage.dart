import 'dart:io';

import 'app_storage.dart';
import 'device_folders.dart';
import 'file_app_storage.dart';
import 'private_folder.dart';

/// The storage of [app] on this device: files of the person who uses this
/// Windows computer or this Mac. On other systems, only in memory.
AppStorage openAppStorage(String app) => switch (appFolder(app)) {
  // The session is in there, too.
  final folder? when Platform.isMacOS => FileAppStorage(
    folder,
    prepare: makePrivate,
  ),
  final folder? => FileAppStorage(folder),
  null => MemoryAppStorage(),
};
