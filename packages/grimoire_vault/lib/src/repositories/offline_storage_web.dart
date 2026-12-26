import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart';

import 'offline_copy.dart';

/// Where this device keeps its copy of the notes: a database of the browser,
/// because its simpler storage has only room for a few megabytes.
OfflineStorage openOfflineStorage() => _BrowserDatabase();

/// A private window, or a full disk, may refuse everything. Then there is no
/// copy, or an older one, and the notes still come from the server.
final class _BrowserDatabase implements OfflineStorage {
  static const _name = 'grimoire.offline';
  static const _texts = 'texts';

  Future<IDBDatabase>? _opening;

  Future<IDBDatabase> _open() => _opening ??= () async {
    final request = window.indexedDB.open(_name, 1)
      ..onupgradeneeded = ((Event event) {
        final database = (event.target! as IDBOpenDBRequest).result;
        (database! as IDBDatabase).createObjectStore(_texts);
      }).toJS;
    return ((await _answer(request))! as IDBDatabase)
      // The browser may close it, such as when the person clears its data.
      ..onclose = ((Event _) => _opening = null).toJS;
  }();

  Future<T?> _try<T>(Future<T?> Function(IDBDatabase database) run) async {
    try {
      // Rather no copy than a page that waits for one.
      return await _open().then(run).timeout(const Duration(seconds: 5));
      // The browser throws its own objects, which are no Exception.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      _opening = null;
      return null;
    }
  }

  @override
  Future<String?> read(String name) => _try<String?>((database) async {
    final store = database.transaction(_texts.toJS).objectStore(_texts);
    return (await _answer(store.get(name.toJS)) as JSString?)?.toDart;
  });

  @override
  Future<Map<String, String>> readAll(String prefix) async =>
      await _try((database) async {
        final store = database.transaction(_texts.toJS).objectStore(_texts);
        final range = _startingWith(prefix);
        // Both at once: the transaction ends as soon as nothing is asked of it.
        final (names, texts) = await (
          _answer(store.getAllKeys(range)),
          _answer(store.getAll(range)),
        ).wait;
        return Map.fromIterables(
          (names! as JSArray<JSString>).toDart.map((name) => name.toDart),
          (texts! as JSArray<JSString>).toDart.map((text) => text.toDart),
        );
      }) ??
      const {};

  @override
  Future<void> change({
    String? clear,
    Map<String, String> write = const {},
    List<String> remove = const [],
  }) => _try((database) async {
    final transaction = database.transaction(_texts.toJS, 'readwrite');
    final done = Completer<void>();
    transaction
      ..oncomplete = ((Event _) => done.complete()).toJS
      ..onabort = ((Event _) {
        done.completeError(StateError('The browser did not keep this.'));
      }).toJS;
    final store = transaction.objectStore(_texts);
    if (clear != null) {
      store.delete(_startingWith(clear));
    }
    for (final name in remove) {
      store.delete(name.toJS);
    }
    for (final MapEntry(:key, :value) in write.entries) {
      store.put(value.toJS, key.toJS);
    }
    await done.future;
  });

  static IDBKeyRange _startingWith(String prefix) =>
      IDBKeyRange.bound(prefix.toJS, '$prefix\uffff'.toJS);

  static Future<JSAny?> _answer(IDBRequest request) {
    final done = Completer<JSAny?>();
    request
      ..onsuccess = ((Event _) => done.complete(request.result)).toJS
      ..onerror = ((Event _) {
        done.completeError(StateError('The browser did not answer.'));
      }).toJS;
    return done.future;
  }
}
