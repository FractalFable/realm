import 'one_line.dart';

/// The most characters that a song's title or its artist can have.
const maxSongTextLength = 80;

/// The most songs that one table can wait for, so that nobody fills the list.
const maxWaitingSongs = 3;

/// After this long, a song request no longer counts, whatever became of it. So
/// guests do not see what somebody else wanted at their table the day before.
const songRequestLifetime = Duration(hours: 6);

/// [input] as it is stored as a song's title or its artist, or `null` if it is
/// too long, looks blank, or has characters that nobody sees.
String? normalizeSongText(String input) {
  final text = normalizeLine(input, maxLength: maxSongTextLength);
  return text == null || text.contains(_halfCharacter) ? null : text;
}

/// Half of an emoji, which Postgres refuses.
final _halfCharacter = RegExp(r'[\ud800-\udfff]', unicode: true);

/// What became of a song that a guest asked for.
enum SongRequestStatus {
  /// Staff have not decided yet, or it has not been its turn.
  waiting,

  /// It was played.
  played,

  /// Staff will not play it.
  declined;

  /// Parses a [SongRequestStatus] from its [name].
  static SongRequestStatus fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'status', 'Unknown SongRequestStatus.'));
}
