import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'music_files.dart';
import 'music_output.dart';
import 'music_track.dart';

/// The music of [app] in the apps for Windows and macOS. Outside of them and of
/// browsers, nothing can play it yet.
(MusicFiles, MusicOutput)? openMusic(String app) =>
    switch (Platform.environment) {
      {'APPDATA': final folder} when Platform.isWindows => (
        FolderMusicFiles(Directory('$folder\\Realm\\$app-music')),
        DeviceMusicOutput(),
      ),
      {'HOME': final home} when Platform.isMacOS => (
        FolderMusicFiles(
          Directory('$home/Library/Application Support/Realm/$app-music'),
        ),
        DeviceMusicOutput(),
      ),
      _ => null,
    };

/// Where Flutter puts what comes with the app.
String get _assets {
  final program = File(Platform.resolvedExecutable).parent;
  return Platform.isMacOS
      ? '${program.parent.path}/Frameworks/App.framework/Resources/flutter_assets'
      : '${program.path}/data/flutter_assets';
}

/// The files in [_folder], where the player puts them.
class FolderMusicFiles(final Directory _folder) implements MusicFiles {
  @override
  String get folder => _folder.path;

  @override
  Future<List<String>> list() async {
    final names = <String>[];
    try {
      await for (final entry in _folder.list()) {
        final name = entry.uri.pathSegments.last;
        if (entry is File && musicFilePattern.hasMatch(name)) names.add(name);
      }
    } on FileSystemException {
      // There is no folder yet, or it belongs to somebody else.
    }
    return names;
  }

  @override
  Future<String?> open(MusicTrack track) async {
    final path = track.isOwn
        ? '${_folder.path}/${track.file}'
        : '$_assets/packages/corsair_music/music/${track.file}';
    final file = File(path);
    if (!file.existsSync()) return null;
    return Platform.isWindows ? path.replaceAll('/', r'\') : path;
  }

  @override
  void release(String place) {}

  @override
  Future<({List<String> added, int refused})> add() async {
    try {
      await _folder.create(recursive: true);
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [_folder.path]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [_folder.path]);
      }
    } on IOException {
      // The page says where it is.
    }
    return (added: const <String>[], refused: 0);
  }

  @override
  Future<void> remove(String file) async {}
}

/// Plays songs with `windows/runner/music_player.cpp` or
/// `macos/Runner/MusicPlayer.swift` of the app.
class DeviceMusicOutput implements MusicOutput {
  /// The way to that player.
  static const channel = MethodChannel('corsair/music');

  /// How often it is asked whether the song has ended.
  static const _pause = Duration(milliseconds: 500);

  @override
  void Function(MusicEvent event)? onEvent;

  Timer? _watch;

  /// Goes up with each song, so that no answer counts for the next one.
  int _song = 0;

  @override
  void play(String place, {required double volume}) {
    final song = ++_song;
    unawaited(_start(song, place, volume));
    _watchSong();
  }

  Future<void> _start(int song, String place, double volume) async {
    try {
      await channel.invokeMethod<void>('play', {
        'file': place,
        'volume': volume,
      });
    } on PlatformException {
      _tell(song, .failed);
    } on MissingPluginException {
      _tell(song, .failed);
    }
  }

  void _watchSong() {
    final song = _song;
    _watch?.cancel();
    _watch = Timer.periodic(_pause, (_) => unawaited(_look(song)));
  }

  Future<void> _look(int song) async {
    switch (await _ask('state')) {
      case 'ended':
        _tell(song, .ended);
      case final String state when state.startsWith('failed'):
        _tell(song, .failed);
    }
  }

  void _tell(int song, MusicEvent event) {
    if (song != _song) return;
    // Once, also if two answers were on their way.
    stop();
    onEvent?.call(event);
  }

  @override
  void pause() {
    _watch?.cancel();
    unawaited(_ask('pause'));
  }

  @override
  void resume() {
    _watchSong();
    unawaited(_ask('resume'));
  }

  @override
  void stop() {
    _song++;
    _watch?.cancel();
    unawaited(_ask('stop'));
  }

  @override
  void setVolume(double value) => unawaited(_ask('volume', {'volume': value}));

  static Future<Object?> _ask(String method, [Object? arguments]) async {
    try {
      return await channel.invokeMethod<Object?>(method, arguments);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
