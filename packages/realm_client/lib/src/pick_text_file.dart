import 'dart:convert';

import 'pick_files.dart' if (dart.library.js_interop) 'pick_files_web.dart';
import 'text_file.dart';

/// More than a browser keeps for an app. A larger file is a wrong one.
const _maxBytes = 50 * 1024 * 1024;

/// Asks the person for a file with text of the kinds in [accept], such as
/// `.json`. Gives `null` if they choose none, and where [canPickFiles] is not.
Future<TextFile?> pickTextFile({String accept = ''}) async {
  final file = await pickFile(accept: accept, maxBytes: _maxBytes);
  if (file == null) return null;
  String? text;
  if (file.bytes case final bytes?) {
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      // It is no text.
    }
  }
  return TextFile(name: file.path, text: text);
}
