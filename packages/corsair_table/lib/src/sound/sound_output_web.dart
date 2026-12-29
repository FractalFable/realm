import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/services.dart';
import 'package:web/web.dart';

import 'sound_output.dart' show SoundOutput;
import 'table_sound.dart';

export 'sound_output.dart' show SoundOutput;

/// Plays sounds in this browser.
SoundOutput openSoundOutput() => _BrowserOutput();

final class _BrowserOutput implements SoundOutput {
  AudioContext? _context;
  final Map<TableSound, Future<AudioBuffer>> _buffers = {};

  /// What is played or waits for it, and when it starts.
  final Map<AudioBufferSourceNode, double> _sources = {};

  /// Goes up when what has been asked for is no longer wanted.
  int _round = 0;

  /// How late a sound may be. After that it no longer fits what is seen.
  static const _patience = Duration(milliseconds: 400);

  @override
  void prepare() {
    for (final sound in TableSound.values) {
      _load(sound).ignore();
    }
  }

  @override
  void play(
    TableSound sound, {
    required double volume,
    required Duration after,
    double pitch = 1,
  }) {
    // A page stays silent until somebody has touched it. What happened before
    // must not all be heard at the first touch.
    if (!_hasBeenTouched) return;
    unawaited(_play(sound, volume, after, pitch));
  }

  /// Older browsers don't say. Those only let the sound wait for a touch, and
  /// by then it is too late for it.
  bool get _hasBeenTouched {
    final navigator = window.navigator;
    return !navigator.has('userActivation') ||
        navigator.userActivation.hasBeenActive;
  }

  @override
  void stop({bool onlyWaiting = false}) {
    _round++;
    final now = _context?.currentTime ?? 0;
    for (final MapEntry(key: source, value: start) in {..._sources}.entries) {
      if (!onlyWaiting || start > now) source.stop();
    }
  }

  Future<void> _play(
    TableSound sound,
    double volume,
    Duration after,
    double pitch,
  ) async {
    try {
      // When one is wanted, the others soon are, too.
      prepare();
      final round = _round;
      final asked = Stopwatch()..start();
      final context = _context ??= AudioContext();
      if (context.state != 'running') await context.resume().toDart;
      final buffer = await _load(sound);
      // A click is still heard when it leaves the table.
      final isUnwanted = round != _round && sound != .tap;
      if (isUnwanted || asked.elapsed > _patience + after) return;
      final wait = after - asked.elapsed;
      final gain = context.createGain()
        ..gain.value = volume
        ..connect(context.destination);
      final start =
          context.currentTime +
          (wait.isNegative ? 0 : wait.inMicroseconds / 1e6);
      final source = context.createBufferSource()
        ..buffer = buffer
        ..playbackRate.value = pitch
        ..connect(gain)
        ..start(start);
      _sources[source] = start;
      source.onended = ((Event _) => _sources.remove(source)).toJS;
      // The game goes on in a browser that cannot play anything.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {}
  }

  Future<AudioBuffer> _load(TableSound sound) =>
      _buffers[sound] ??= _decode(sound);

  Future<AudioBuffer> _decode(TableSound sound) async {
    try {
      final file = await rootBundle.load(sound.asset);
      // A copy, because the browser takes the bytes away.
      final bytes = Uint8List.fromList(Uint8List.sublistView(file));
      // This one can do it before the player has touched anything.
      final decoder = OfflineAudioContext(1.toJS, 1, 48000);
      return await decoder.decodeAudioData(bytes.buffer.toJS).toDart;
      // Whatever went wrong, the next time may be better.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      _buffers.remove(sound)?.ignore();
      rethrow;
    }
  }
}
