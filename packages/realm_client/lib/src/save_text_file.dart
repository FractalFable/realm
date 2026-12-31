import 'dart:convert';
import 'dart:typed_data';

import 'device_folders.dart';
import 'save_in_folder.dart';

/// Saves [text] as a file called [name] in the downloads of this Windows
/// computer or this Mac. Returns `false` where that is not possible, as on other
/// systems.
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
}) => switch (downloadsFolder()) {
  final folder? => saveInFolder(folder, name: name, bytes: bytes),
  null => false,
};
