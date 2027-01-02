import 'dart:js_interop';
import 'dart:typed_data';

import 'package:realm_client/browser_shelf.dart';

import 'card_picture_store.dart';

/// The pictures of [app] in this browser.
CardPictureStore openCardPictureStore(String app) =>
    _BrowserCardPictureStore('$app-card-pictures');

/// In a database, because the storage for texts has room for a few only.
final class _BrowserCardPictureStore(final String _name)
    implements CardPictureStore {
  /// How often a picture was changed since the page was opened.
  final Map<String, int> _changes = {};

  late final _shelf = BrowserShelf(_name, 'pictures');

  @override
  Future<Map<String, int>> list() async {
    final keys = await _shelf.ask<JSArray<JSAny?>>(
      'readonly',
      (shelf) => shelf.getAllKeys(),
    );
    return {
      for (final key in keys?.toDart ?? const <JSAny?>[])
        if (key.dartify() case final String number)
          number: _changes[number] ?? 0,
    };
  }

  @override
  Future<Uint8List?> read(String number) async {
    final file = await _shelf.ask<JSAny?>(
      'readonly',
      (shelf) => shelf.get(number.toJS),
    );
    return switch (file.dartify()) {
      final Uint8List bytes => bytes,
      _ => null,
    };
  }

  @override
  Future<bool> write(String number, Uint8List bytes) async {
    final key = await _shelf.ask<JSAny?>(
      'readwrite',
      (shelf) => shelf.put(bytes.toJS, number.toJS),
    );
    if (key == null) return false;
    _changes.update(number, (count) => count + 1, ifAbsent: () => 1);
    return true;
  }

  @override
  Future<void> remove(String number) =>
      _shelf.ask<JSAny?>('readwrite', (shelf) => shelf.delete(number.toJS));

  @override
  Future<void> Function()? get openFolder => null;
}
