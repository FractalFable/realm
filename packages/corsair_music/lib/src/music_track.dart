import 'package:meta/meta.dart';

/// A song that can be played.
@immutable
class MusicTrack {
  /// A song that comes with the app: [file] in `music/`.
  const new({
    required this.file,
    required this.title,
    required String this.artist,
  });

  /// A file of the player, which says nothing but its name.
  const new own(this.file) : title = null, artist = null;

  /// The name of the file.
  final String file;
  final String? title;

  /// Who made it, or `null` for a file of the player.
  final String? artist;

  /// Whether the player brought it.
  bool get isOwn => artist == null;

  /// What the device remembers it by. An own file can have the name of another.
  String get id => isOwn ? 'own/$file' : file;

  /// What the player sees: for an own file, its name without the ending.
  String get label => title ?? file.replaceFirst(RegExp(r'\.[^.]+$'), '');

  @override
  bool operator ==(Object other) => other is MusicTrack && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// What comes with the app. `music/README.md` says where each song is from.
const bundledMusic = <MusicTrack>[];

/// The endings of files that can be songs. What a device cannot play is skipped.
final musicFilePattern = RegExp(
  r'\.(mp3|m4a|aac|flac|wav|ogg|oga|opus|wma)$',
  caseSensitive: false,
);
