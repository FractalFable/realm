import 'music_track.dart';

/// Where songs are: those of the app, and those that the player has added on
/// this device.
abstract interface class MusicFiles {
  /// The names of the player's own files.
  Future<List<String>> list();

  /// Where the output finds [track], or `null` if it is gone. Give it back with
  /// [release].
  Future<String?> open(MusicTrack track);

  /// Says that nothing plays from [place] any more.
  void release(String place);

  /// The folder that the player puts songs into, or `null` where the app asks
  /// for files with [add].
  String? get folder;

  /// Shows [folder], or asks the player for files and keeps them. Gives the
  /// names of those that are new, and how many the device had no room for. Call
  /// this straight from a tap, or a browser refuses.
  Future<({List<String> added, int refused})> add();

  /// Forgets an own file. Only where there is no [folder]: a file in there can be
  /// the only one that the player has.
  Future<void> remove(String file);
}
