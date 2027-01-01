import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/services.dart';
import 'package:web/web.dart';

import 'music_files.dart';
import 'music_output.dart';
import 'music_track.dart';

/// The music of [app] in this browser.
(MusicFiles, MusicOutput)? openMusic(String app) =>
    (_BrowserMusicFiles('$app-music'), _BrowserMusicOutput());

/// Keeps own files in a database, because the storage for texts has room for a
/// few pictures only.
///
/// A private window, or a full device, can refuse. That is no reason for an app
/// to stop.
final class _BrowserMusicFiles(final String _name) implements MusicFiles {
  static const _shelf = 'songs';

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

  /// What [ask] gets from the songs, or `null` if the browser refuses.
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
  String? get folder => null;

  @override
  Future<List<String>> list() async {
    final keys = await _try<JSArray<JSAny?>>(
      'readonly',
      (shelf) => shelf.getAllKeys(),
    );
    return [
      for (final key in keys?.toDart ?? const <JSAny?>[])
        if (key.dartify() case final String name) name,
    ];
  }

  @override
  Future<String?> open(MusicTrack track) async {
    if (track.isOwn) {
      final file = await _try<JSAny?>(
        'readonly',
        (shelf) => shelf.get(track.file.toJS),
      );
      return file.isA<Blob>() ? URL.createObjectURL(file! as Blob) : null;
    }
    try {
      final file = await rootBundle.load(
        'packages/corsair_music/music/${track.file}',
      );
      final bytes = Uint8List.sublistView(file);
      return URL.createObjectURL(
        Blob([bytes.toJS].toJS, BlobPropertyBag(type: 'audio/mpeg')),
      );
      // Such as without a connection. Flutter throws its own type.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  @override
  void release(String place) => URL.revokeObjectURL(place);

  @override
  Future<({List<String> added, int refused})> add() async {
    final files = await _pick();
    final added = <String>[];
    for (final file in files) {
      final key = await _try<JSAny?>(
        'readwrite',
        (shelf) => shelf.put(file, file.name.toJS),
      );
      if (key != null) added.add(file.name);
    }
    // Otherwise the browser may delete them when the device gets full. It can ask
    // the player first, and nothing waits for the answer.
    if (added.isNotEmpty) unawaited(_askToKeep());
    return (added: added, refused: files.length - added.length);
  }

  static Future<void> _askToKeep() async {
    try {
      await window.navigator.storage.persist().toDart;
      // Browsers without it, and those that refuse, keep them anyway for now.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {}
  }

  static Future<List<File>> _pick() {
    final input = HTMLInputElement()
      ..type = 'file'
      ..accept = 'audio/*'
      ..multiple = true
      ..hidden = true.toJS;
    final chosen = Completer<List<File>>();
    void finish(List<File> files) {
      if (!chosen.isCompleted) chosen.complete(files);
      input.remove();
    }

    input
      ..onChange.listen((_) {
        final files = input.files;
        finish([
          for (var i = 0; i < (files?.length ?? 0); i++) ?files!.item(i),
        ]);
      })
      ..addEventListener('cancel', ((Event _) => finish(const [])).toJS);
    // Safari on an iPhone answers only for one that is on the page.
    document.body!.append(input);
    input.click();
    return chosen.future;
  }

  @override
  Future<void> remove(String file) =>
      _try<JSAny?>('readwrite', (shelf) => shelf.delete(file.toJS));
}

final class _BrowserMusicOutput implements MusicOutput {
  @override
  void Function(MusicEvent event)? onEvent;

  /// What plays the song now. Each song has one of its own, so that nothing
  /// that comes late counts for the next one.
  HTMLAudioElement? _audio;

  /// Whether the song should be heard now.
  bool _isWanted = false;

  /// Whether the browser waits for somebody to touch the page.
  bool _isWaiting = false;
  late final JSFunction _onTouch = ((Event _) => _start()).toJS;
  static const _touches = ['pointerdown', 'pointerup', 'keydown'];

  @override
  void play(String place, {required double volume}) {
    stop();
    final audio = HTMLAudioElement()
      ..src = place
      ..volume = volume;
    void on(String name, void Function() run) => audio.addEventListener(
      name,
      ((Event _) {
        if (identical(audio, _audio)) run();
      }).toJS,
    );
    on('ended', () => onEvent?.call(.ended));
    on('error', () => onEvent?.call(.failed));
    on('pause', () {
      if (!_isWanted || !audio.paused || audio.ended) return;
      _isWanted = false;
      onEvent?.call(.paused);
    });
    on('play', () {
      if (_isWanted || audio.paused) return;
      _isWanted = true;
      onEvent?.call(.resumed);
    });
    _audio = audio;
    resume();
  }

  @override
  void resume() {
    _isWanted = true;
    _start();
  }

  void _start() {
    final audio = _audio;
    if (audio == null || !_isWanted) return _waitForTouch(false);
    unawaited(_try(audio));
  }

  Future<void> _try(HTMLAudioElement audio) async {
    try {
      await audio.play().toDart;
      _waitForTouch(false);
      // The browser throws its own objects, which are no Exception.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      // A page stays silent until somebody has touched it. What cannot be
      // played is an event of its own.
      if (identical(audio, _audio) && '$error'.contains('NotAllowed')) {
        _waitForTouch(true);
      }
    }
  }

  void _waitForTouch(bool value) {
    if (value == _isWaiting) return;
    _isWaiting = value;
    for (final touch in _touches) {
      value
          ? document.addEventListener(touch, _onTouch, true.toJS)
          : document.removeEventListener(touch, _onTouch, true.toJS);
    }
  }

  @override
  void pause() {
    _isWanted = false;
    _waitForTouch(false);
    _audio?.pause();
  }

  @override
  void stop() {
    pause();
    _audio = null;
  }

  @override
  void setVolume(double value) => _audio?.volume = value;
}
