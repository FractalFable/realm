import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'save_in_folder.dart';

/// Saves [text] as a file called [name] in the downloads of this Windows
/// computer. Returns `false` where that is not possible, as on other systems.
bool saveTextFile({
  required String name,
  required String text,
  String type = 'text/plain',
}) => saveFile(name: name, bytes: utf8.encode(text), type: type);

/// The same for a file that is no text.
bool saveFile({
  required String name,
  required Uint8List bytes,
  required String type,
}) => switch (Platform.environment['USERPROFILE']) {
  final home? when Platform.isWindows => saveInFolder(
    Directory('$home/Downloads'),
    name: name,
    bytes: bytes,
  ),
  _ => false,
};
