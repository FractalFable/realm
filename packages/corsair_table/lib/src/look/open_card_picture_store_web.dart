import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart';

import 'card_picture_store.dart';

/// The pictures of [app] in this browser.
CardPictureStore openCardPictureStore(String app) =>
    _BrowserCardPictureStore('$app-card-pictures');

/// In a database, because the storage for texts has room for a few only.
///
/// A private window, or a full device, can refuse. That is no reason for an app
/// to stop.
final class _BrowserCardPictureStore(final String _name)
    implements CardPictureStore {
  static const _shelf = 'pictures';

  /// How often a picture was changed since the page was opened.
  final Map<String, int> _changes = {};

  late final Future<IDBDatabase> _database = _open();

  Future<IDBDatabase> _open() {
    final request = window.indexedDB.open(_name, 1);
    request.onupgradeneeded = ((Event _) {
      (request.result! as IDBDatabase).createObjectStore(_shelf);
    }).toJS;
    return _answer<IDBDatabase>(request);
  }

  static Future<T> _answer<T extends JSAny?>(IDBRequest request) {
    final answer = Completer<T>();
    request
      ..onsuccess = ((Event _) => answer.complete(request.result as T)).toJS
      ..onerror = ((Event _) => answer.completeError(
        StateError(request.error?.message ?? 'The browser refused.'),
      )).toJS;
    return answer.future;
  }

  /// What [ask] gets from the pictures, or `null` if the browser refuses.
  Future<T?> _try<T extends JSAny?>(
    IDBTransactionMode mode,
    IDBRequest Function(IDBObjectStore shelf) ask,
  ) async {
    try {
      final transaction = (await _database).transaction(_shelf.toJS, mode);
      final done = Completer<void>();
      void fail(Event _) {
        if (!done.isCompleted) done.completeError(StateError('Not kept.'));
      }

      transaction
        ..oncomplete = ((Event _) => done.complete()).toJS
        ..onabort = fail.toJS
        ..onerror = fail.toJS;
      final (answer, _) = await (
        _answer<T>(ask(transaction.objectStore(_shelf))),
        // A full device says so only at the end.
        done.future,
      ).wait;
      return answer;
      // The browser throws its own objects, which are no Exception.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Map<String, int>> list() async {
    final keys = await _try<JSArray<JSAny?>>(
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
    final file = await _try<JSAny?>(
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
    final key = await _try<JSAny?>(
      'readwrite',
      (shelf) => shelf.put(bytes.toJS, number.toJS),
    );
    if (key == null) return false;
    _changes.update(number, (count) => count + 1, ifAbsent: () => 1);
    return true;
  }

  @override
  Future<void> remove(String number) =>
      _try<JSAny?>('readwrite', (shelf) => shelf.delete(number.toJS));

  @override
  Future<void> Function()? get openFolder => null;
}
