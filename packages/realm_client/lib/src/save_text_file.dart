/// Saves [text] as a file called [name] on this device. Returns `false` where
/// that is not possible, as outside a browser.
bool saveTextFile({
  required String name,
  required String text,
  String type = 'text/plain',
}) => false;
