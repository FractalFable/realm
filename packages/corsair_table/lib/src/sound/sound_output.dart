import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'table_sound.dart';

/// Where sounds are played.
abstract interface class SoundOutput {
  /// Loads all sounds, so that the first one is not late.
  void prepare();

  /// Plays [sound] once, [after] some time. [volume] is between 0 and 1.
  void play(
    TableSound sound, {
    required double volume,
    required Duration after,
  });

  /// Forgets what is still to come, and ends also what is heard now unless
  /// [onlyWaiting].
  void stop({bool onlyWaiting = false});
}

/// Plays sounds in the Windows app. Outside of it and of browsers, nothing can.
SoundOutput openSoundOutput() =>
    defaultTargetPlatform == .windows ? WindowsSoundOutput() : const _Silence();

/// Plays sounds with `windows/runner/sound_player.cpp` of the app.
class WindowsSoundOutput implements SoundOutput {
  /// The way to that player.
  static const channel = MethodChannel('corsair/sounds');

  Future<void>? _loaded;
  final Set<Timer> _waiting = {};

  @override
  void prepare() => unawaited(_loaded ??= _load());

  Future<void> _load() async {
    for (final sound in TableSound.values) {
      final file = await rootBundle.load(sound.asset);
      await _call('load', {
        'name': sound.name,
        'file': Uint8List.sublistView(file),
      });
    }
  }

  /// One that is not loaded yet stays silent, because it would come too late.
  @override
  void play(
    TableSound sound, {
    required double volume,
    required Duration after,
  }) {
    prepare();
    void start() =>
        unawaited(_call('play', {'name': sound.name, 'volume': volume}));
    if (after == .zero) return start();
    late final Timer timer;
    timer = Timer(after, () {
      _waiting.remove(timer);
      start();
    });
    _waiting.add(timer);
  }

  @override
  void stop({bool onlyWaiting = false}) {
    for (final timer in _waiting) {
      timer.cancel();
    }
    _waiting.clear();
    if (!onlyWaiting) unawaited(_call('stop'));
  }

  static Future<void> _call(String method, [Object? arguments]) async {
    try {
      await channel.invokeMethod<Object?>(method, arguments);
    } on PlatformException {
      // Such as on a computer without speakers.
    } on MissingPluginException {
      // Such as in tests.
    }
  }
}

class const _Silence() implements SoundOutput {
  @override
  void prepare() {}

  @override
  void play(
    TableSound sound, {
    required double volume,
    required Duration after,
  }) {}

  @override
  void stop({bool onlyWaiting = false}) {}
}
