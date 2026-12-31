import 'dart:io';

/// Where the app named [app] keeps its files for the person who uses this
/// Windows computer or this Mac. On other systems, `null`.
Directory? appFolder(String app) => switch (Platform.environment) {
  {'APPDATA': final folder} when Platform.isWindows => Directory(
    '$folder/Realm/$app',
  ),
  {'HOME': final home} when Platform.isMacOS => Directory(
    '$home/Library/Application Support/Realm/$app',
  ),
  _ => null,
};

/// The downloads of that person. On other systems, `null`.
Directory? downloadsFolder() => switch (Platform.environment) {
  {'USERPROFILE': final home} when Platform.isWindows => Directory(
    '$home/Downloads',
  ),
  {'HOME': final home} when Platform.isMacOS => Directory('$home/Downloads'),
  _ => null,
};
