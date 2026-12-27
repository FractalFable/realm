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

/// Only a browser can play something.
SoundOutput openSoundOutput() => const _Silence();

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
