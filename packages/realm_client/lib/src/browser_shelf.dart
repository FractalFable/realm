import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart';

/// One shelf of the database [_name] in this browser, with a value under each
/// key.
///
/// A private window, or a full device, can refuse. That is no reason for an app
/// to stop.
final class BrowserShelf(final String _name, final String _shelf) {
  Future<IDBDatabase>? _opening;

  Future<IDBDatabase> _open() => _opening ??= () async {
    final request = window.indexedDB.open(_name, 1);
    request.onupgradeneeded = ((Event _) {
      (request.result! as IDBDatabase).createObjectStore(_shelf);
    }).toJS;
    return (await _answer<IDBDatabase>(request))
      // The browser may close it, such as when the person clears its data.
      ..onclose = ((Event _) => _opening = null).toJS;
  }();

  static Future<T> _answer<T extends JSAny?>(IDBRequest request) {
    final answer = Completer<T>();
    request
      ..onsuccess = ((Event _) => answer.complete(request.result as T)).toJS
      ..onerror = ((Event _) => answer.completeError(
        StateError(request.error?.message ?? 'The browser refused.'),
      )).toJS;
    return answer.future;
  }

  /// What [request] gets from the shelf, or `null` if the browser refuses.
  Future<T?> ask<T extends JSAny?>(
    IDBTransactionMode mode,
    IDBRequest Function(IDBObjectStore shelf) request,
  ) async {
    try {
      final transaction = (await _open()).transaction(_shelf.toJS, mode);
      final done = Completer<void>();
      void fail(Event _) {
        if (!done.isCompleted) done.completeError(StateError('Not kept.'));
      }

      transaction
        ..oncomplete = ((Event _) => done.complete()).toJS
        ..onabort = fail.toJS
        ..onerror = fail.toJS;
      final (answer, _) = await (
        _answer<T>(request(transaction.objectStore(_shelf))),
        // A full device says so only at the end.
        done.future,
      ).wait;
      return answer;
      // The browser throws its own objects, which are no Exception.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      _opening = null;
      return null;
    }
  }
}
