/// Lets the browser ask before the page closes or reloads, whenever [isNeeded]
/// says so at that moment. Call what this returns to stop it.
///
/// Only a browser can, and those on iPhones and iPads don't. Where the app has a
/// window of its own, it asks by itself.
void Function() askBeforePageExit(bool Function() isNeeded) => () {};
