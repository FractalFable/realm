/// Fewest characters that a player's handle may have.
const minHandleLength = 3;

/// Most characters that a player's handle may have.
const maxHandleLength = 24;

/// Why a handle is refused.
enum HandleProblem {
  /// Not [minHandleLength] to [maxHandleLength] characters.
  length,

  /// Something other than letters, digits, spaces, `_` and `-`.
  characters,
}

/// Checks a player's [handle] without the spaces around it, and returns `null`
/// if it is fine. Letters can be of any language.
HandleProblem? checkHandle(String handle) {
  final text = handle.trim();
  // As Postgres counts them, so not in halves of a character.
  final length = text.runes.length;
  if (length < minHandleLength || length > maxHandleLength) {
    return .length;
  }
  return _handle.hasMatch(text) ? null : .characters;
}

/// Accents can follow their letter, as macOS writes them and as Thai and Hindi
/// need it, but not so many that they cover the lines around. Some letters are
/// invisible, and would make two handles look the same.
final _handle = RegExp(
  r'^(?:(?!\p{Default_Ignorable_Code_Point})[\p{L}\p{Nd}]'
  r'(?:(?!\p{Default_Ignorable_Code_Point})\p{M}){0,3}|[ _-])+$',
  unicode: true,
);
