import 'dart:js_interop';

import 'app_storage.dart';
import 'browser_shelf.dart';
import 'long_texts.dart';

/// The long texts of [app] in this browser: in a database, because [storage] has
/// no room for them.
LongTexts openLongTexts(String app, AppStorage storage) =>
    _BrowserLongTexts(BrowserShelf('$app-texts', 'texts'));

final class const _BrowserLongTexts(final BrowserShelf _shelf)
    implements LongTexts {
  @override
  Future<String?> read(String name) async => (await _shelf.ask<JSString?>(
    'readonly',
    (shelf) => shelf.get(name.toJS),
  ))?.toDart;

  @override
  Future<bool> write(String name, String text) async =>
      await _shelf.ask<JSAny?>(
        'readwrite',
        (shelf) => shelf.put(text.toJS, name.toJS),
      ) !=
      null;

  @override
  Future<void> remove(String name) =>
      _shelf.ask<JSAny?>('readwrite', (shelf) => shelf.delete(name.toJS));
}
