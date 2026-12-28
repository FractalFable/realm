/// [name] with [suffix] once at its end, and short enough for a server, which
/// takes at most 80 UTF-16 code units.
String nameWithSuffix(String name, String suffix) {
  final base = name.endsWith(suffix)
      ? name.substring(0, name.length - suffix.length)
      : name;
  final short = StringBuffer();
  for (final rune in base.runes) {
    final character = String.fromCharCode(rune);
    if (short.length + character.length + suffix.length > 80) {
      break;
    }
    short.write(character);
  }
  return '$short$suffix';
}
