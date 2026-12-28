import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart';

/// Saves [text] as a file called [name], as a download of the browser.
bool saveTextFile({
  required String name,
  required String text,
  String type = 'text/plain',
}) => _save(
  name,
  Blob([text.toJS].toJS, BlobPropertyBag(type: '$type;charset=utf-8')),
);

/// The same for a file that is no text.
bool saveFile({
  required String name,
  required Uint8List bytes,
  required String type,
}) => _save(name, Blob([bytes.toJS].toJS, BlobPropertyBag(type: type)));

bool _save(String name, Blob file) {
  final url = URL.createObjectURL(file);
  final link = HTMLAnchorElement()
    ..href = url
    ..download = name;
  document.body!.append(link);
  link
    ..click()
    ..remove();
  // The download may not have started yet.
  Timer(const Duration(minutes: 1), () => URL.revokeObjectURL(url));
  return true;
}
