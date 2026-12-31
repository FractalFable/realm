import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:realm_client/realm_client.dart';

import 'music_files.dart';
import 'music_output.dart';
import 'music_track.dart';
import 'open_music.dart' if (dart.library.js_interop) 'open_music_web.dart';

/// Plays one song after the other while the app is open. What the player chose
/// stays on this device.
class MusicPlayer extends ChangeNotifier {
  /// Reads from [_storage] what the player chose.
  MusicPlayer(
    this._storage, {
    required this._files,
    required this._output,
    this.bundled = bundledMusic,
  }) : _isOn = _storage.read(_offName) == null,
       _onlyOwn = _storage.read(_onlyOwnName) != null,
       _currentId = _storage.read(_songName),
       _volume = switch (int.tryParse(_storage.read(_volumeName) ?? '')) {
         final volume? => volume.clamp(0, maxVolume),
         null => 4,
       } {
    _output.onEvent = _onEvent;
  }

  /// The music of [app] on this device, or `null` where it cannot play any.
  static MusicPlayer? open(String app, AppStorage storage) =>
      switch (openMusic(app)) {
        (final files, final output) => MusicPlayer(
          storage,
          files: files,
          output: output,
        ),
        null => null,
      };

  static const _offName = 'music.off';
  static const _volumeName = 'music.volume';
  static const _songName = 'music.song';
  static const _onlyOwnName = 'music.onlyOwn';

  /// The highest [volume].
  static const maxVolume = 10;

  final AppStorage _storage;
  final MusicFiles _files;
  final MusicOutput _output;

  /// The songs that come with the app.
  final List<MusicTrack> bundled;

  List<MusicTrack> _own = const [];
  String? _currentId;
  bool _isOn;
  bool _onlyOwn;
  int _volume;

  /// What could not be played, by its ID.
  final Set<String> _broken = {};

  /// Where the current song is, once the output has it.
  String? _place;

  /// Whether the current song is on its way to the output.
  bool _isOpening = false;

  /// Goes up when a song that is still being opened is no longer wanted.
  int _round = 0;
  int _lists = 0;
  bool _hasStarted = false;
  bool _isDisposed = false;

  /// The songs that the player has added.
  List<MusicTrack> get own => _own;

  /// Whether the songs of the app are left out, which needs own ones.
  bool get onlyOwn => _onlyOwn && _own.isNotEmpty;
  set onlyOwn(bool value) {
    if (value == _onlyOwn) return;
    final before = current;
    _onlyOwn = value;
    _keep(_onlyOwnName, value ? 'true' : null);
    _follow(before);
  }

  /// What is played, in this order, and then from the start again.
  List<MusicTrack> get queue => onlyOwn ? _own : [...bundled, ..._own];

  /// The song that plays, or that would.
  MusicTrack? get current {
    final songs = queue;
    return songs.where((song) => song.id == _currentId).firstOrNull ??
        songs.firstOrNull;
  }

  /// Whether music is wanted and there is some. In a browser, it is heard from
  /// the first touch on.
  bool get isPlaying => _isOn && !isStuck && current != null;

  /// Whether none of the songs could be played.
  bool get isStuck =>
      queue.isNotEmpty && queue.every((song) => _broken.contains(song.id));

  /// Whether [track] could not be played.
  bool isBroken(MusicTrack track) => _broken.contains(track.id);

  /// See [MusicFiles.folder].
  String? get folder => _files.folder;

  /// How loud the music is, from 0 to [maxVolume].
  int get volume => _volume;
  set volume(int value) {
    final next = value.clamp(0, maxVolume);
    if (next == _volume) return;
    _volume = next;
    _keep(_volumeName, '$next');
    _output.setVolume(_loudness);
    notifyListeners();
  }

  /// People hear loudness in steps that grow, so the middle is a quarter.
  double get _loudness => (_volume / maxVolume) * (_volume / maxVolume);

  /// Looks which songs there are, and plays unless the player has paused it.
  Future<void> start() async {
    await refresh();
    if (_isDisposed) return;
    _hasStarted = true;
    _follow(current);
  }

  /// Looks again which own songs there are.
  Future<void> refresh() async {
    final list = ++_lists;
    final names = await _files.list();
    if (_isDisposed || list != _lists) return;
    names.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final before = current;
    _own = [for (final name in names) .own(name)];
    _follow(before);
  }

  /// Changes the song if it is no longer the one [before], and starts one if
  /// there was none until now. The first is left to [start].
  void _follow(MusicTrack? before) {
    final isBusy = _place != null || _isOpening;
    if (_hasStarted && (isBusy ? current != before : isPlaying)) {
      return _settle();
    }
    notifyListeners();
  }

  /// Pauses the song, or goes on with it.
  void toggle() {
    if (isPlaying) {
      _setOn(false);
      _place == null ? _close() : _output.pause();
    } else {
      _setOn(true);
      if (isStuck) _broken.clear();
      _place == null ? unawaited(_open()) : _output.resume();
    }
    notifyListeners();
  }

  /// Plays [track] from its start.
  void choose(MusicTrack track) {
    _broken.remove(track.id);
    _setOn(true);
    _goTo(track);
  }

  /// Goes to the song after this one. It stays paused if it is.
  void next() => _step(1);

  /// Goes to the song before this one. It stays paused if it is.
  void previous() => _step(-1);

  /// See [MusicFiles.add]. Plays the first new song.
  Future<({List<String> added, int refused})> add() async {
    final result = await _files.add();
    if (_isDisposed) return result;
    await refresh();
    if (_isDisposed) return result;
    final first = _own
        .where((song) => result.added.contains(song.file))
        .firstOrNull;
    if (first != null) choose(first);
    return result;
  }

  /// Forgets the own song [track].
  Future<void> remove(MusicTrack track) async {
    await _files.remove(track.file);
    if (!_isDisposed) await refresh();
  }

  void _step(int step) {
    final songs = queue;
    if (songs.isEmpty) return;
    if (isStuck) _broken.clear();
    var index = songs.indexOf(current!);
    do {
      index = (index + step) % songs.length;
    } while (_broken.contains(songs[index].id));
    _goTo(songs[index]);
  }

  void _goTo(MusicTrack track) {
    _currentId = track.id;
    _keep(_songName, track.id);
    _settle();
  }

  /// Starts what is current now, if music is wanted.
  void _settle() {
    _close();
    if (isPlaying) unawaited(_open());
    notifyListeners();
  }

  void _close() {
    _round++;
    _isOpening = false;
    if (_place case final place?) {
      _output.stop();
      _files.release(place);
      _place = null;
    }
  }

  Future<void> _open() async {
    final round = ++_round;
    final track = current;
    if (track == null) return;
    // Another first song, such as a new file, does not take its place.
    _currentId = track.id;
    _isOpening = true;
    final place = await _files.open(track);
    if (_isDisposed || round != _round) {
      if (place != null) _files.release(place);
      return;
    }
    _isOpening = false;
    if (place == null) return _skip(track);
    _place = place;
    _output.play(place, volume: _loudness);
  }

  void _skip(MusicTrack track) {
    _broken.add(track.id);
    if (!isStuck) return _step(1);
    _close();
    notifyListeners();
  }

  void _onEvent(MusicEvent event) {
    final track = current;
    if (_isDisposed || track == null || _place == null) return;
    switch (event) {
      case .ended:
        _step(1);
      case .failed:
        _skip(track);
      case .paused:
        _setOn(false);
        notifyListeners();
      case .resumed:
        _setOn(true);
        notifyListeners();
    }
  }

  void _setOn(bool value) {
    _isOn = value;
    _keep(_offName, value ? null : 'true');
  }

  void _keep(String name, String? text) =>
      text == null ? _storage.remove(name) : _storage.write(name, text);

  @override
  void dispose() {
    _close();
    _output.onEvent = null;
    _isDisposed = true;
    super.dispose();
  }
}
