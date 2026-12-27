import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart';

/// Saves [text] as a file called [name], as a download of the browser.
bool saveTextFile({
  required String name,
  required String text,
  String type = 'text/plain',
}) {
  final url = URL.createObjectURL(
    Blob([text.toJS].toJS, BlobPropertyBag(type: '$type;charset=utf-8')),
  );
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
