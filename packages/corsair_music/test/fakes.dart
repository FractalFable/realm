import 'package:corsair_music/corsair_music.dart';

/// Files in memory.
final class FakeMusicFiles implements MusicFiles {
  /// The own files.
  List<String> own = [];

  /// Files that cannot be opened.
  final Set<String> missing = {};

  /// What [add] finds.
  ({List<String> added, int refused}) picked = (added: const [], refused: 0);

  /// What is open now.
  final List<String> opened = [];

  /// Holds [open] back.
  Future<void>? delay;

  @override
  String? folder;

  @override
  Future<List<String>> list() async => [...own];

  @override
  Future<String?> open(MusicTrack track) async {
    await delay;
    if (missing.contains(track.file)) return null;
    opened.add(track.id);
    return track.id;
  }

  @override
  void release(String place) => opened.remove(place);

  @override
  Future<({List<String> added, int refused})> add() async {
    own = {...own, ...picked.added}.toList();
    return picked;
  }

  @override
  Future<void> remove(String file) async => own.remove(file);
}

/// Remembers what it was told.
final class FakeMusicOutput implements MusicOutput {
  final List<String> calls = [];

  @override
  void Function(MusicEvent event)? onEvent;

  @override
  void play(String place, {required double volume}) =>
      calls.add('play $place ${volume.toStringAsFixed(2)}');

  @override
  void pause() => calls.add('pause');

  @override
  void resume() => calls.add('resume');

  @override
  void stop() => calls.add('stop');

  @override
  void setVolume(double value) =>
      calls.add('volume ${value.toStringAsFixed(2)}');
}
