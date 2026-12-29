import 'package:flutter/foundation.dart';
import 'package:realm_client/realm_client.dart';

import 'sound_output.dart' if (dart.library.js_interop) 'sound_output_web.dart';
import 'table_sound.dart';

/// Plays the sounds of the game, as loud as the player wants them. This stays
/// on the device, also when the player signs out.
class GameSounds extends ChangeNotifier {
  /// Reads from [_storage] what the player chose.
  GameSounds(this._storage, {SoundOutput? output})
    : _output = output ?? openSoundOutput(),
      _isOn = _storage.read(_offName) == null,
      _volume = switch (int.tryParse(_storage.read(_volumeName) ?? '')) {
        final volume? => volume.clamp(0, maxVolume),
        null => 6,
      };

  static const _offName = 'sound.off';
  static const _volumeName = 'sound.volume';

  /// The highest [volume].
  static const maxVolume = 10;

  final AppStorage _storage;
  final SoundOutput _output;
  bool _isOn;
  int _volume;

  /// Whether anything is played.
  bool get isOn => _isOn;
  set isOn(bool value) {
    if (value == _isOn) return;
    _isOn = value;
    if (value) {
      _storage.remove(_offName);
    } else {
      _storage.write(_offName, 'true');
      _output.stop();
    }
    notifyListeners();
  }

  /// How loud everything is, from 0 to [maxVolume].
  int get volume => _volume;
  set volume(int value) {
    final next = value.clamp(0, maxVolume);
    if (next == _volume) return;
    _volume = next;
    _storage.write(_volumeName, '$next');
    notifyListeners();
  }

  /// Gets everything ready, so that also the first sound is in time.
  void prepare() {
    if (_isOn && _volume > 0) _output.prepare();
  }

  /// Forgets what is still to come, as when the player leaves the table.
  void forgetWaiting() => _output.stop(onlyWaiting: true);

  /// Plays [sound] once, [after] some time. A [pitch] of 2 is an octave higher.
  void play(
    TableSound sound, {
    Duration after = Duration.zero,
    double pitch = 1,
  }) {
    if (!_isOn || _volume == 0) return;
    // People hear loudness in steps that grow, so the middle is a quarter.
    final part = _volume / maxVolume;
    _output.play(
      sound,
      volume: part * part * sound.loudness,
      after: after,
      pitch: pitch.clamp(1, 2),
    );
  }
}
