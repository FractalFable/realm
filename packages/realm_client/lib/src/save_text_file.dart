import 'dart:io';

import 'save_in_folder.dart';

/// Saves [text] as a file called [name] in the downloads of this Windows
/// computer. Returns `false` where that is not possible, as on other systems.
bool saveTextFile({
  required String name,
  required String text,
  String type = 'text/plain',
}) => switch (Platform.environment['USERPROFILE']) {
  final home? when Platform.isWindows => saveInFolder(
    Directory('$home/Downloads'),
    name: name,
    text: text,
  ),
  _ => false,
};
