import 'dart:js_interop';

import 'package:web/web.dart';

/// Opens [html] in a new tab and asks the browser to print it. Returns whether
/// the browser allowed that.
///
/// A tab and not a hidden frame, because Safari prints the whole app then.
bool printPage(String html) {
  final page = Blob(
    [html.toJS].toJS,
    BlobPropertyBag(type: 'text/html;charset=utf-8'),
  );
  // The address stays valid until the app is closed, so the tab can reload.
  final tab = window.open(URL.createObjectURL(page), '_blank');
  if (tab == null) {
    return false;
  }
  tab.onload = ((Event _) => tab.print()).toJS;
  return true;
}
