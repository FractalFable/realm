/// [input] as it is stored, or `null` if it has more than [maxLength]
/// characters, looks blank, or has characters that could make it look like
/// another text.
String? normalizeLine(String input, {required int maxLength}) {
  final text = input.trim();
  return text.runes.length > maxLength ||
          !hasVisibleText(text) ||
          text.contains(misleadingCharacters)
      ? null
      : text;
}

/// [lines] as they are stored, each by [normalizeLine] and without blank ones.
/// `null` if there are more than [maxLines], or if one is not a proper line.
List<String>? normalizeLines(
  Iterable<String> lines, {
  required int maxLines,
  required int maxLength,
}) {
  final kept = <String>[];
  for (final line in lines) {
    // Text that is copied from a table has tabs.
    final text = line.replaceAll('\t', ' ').trim();
    if (text.isEmpty) {
      continue;
    }
    final normal = normalizeLine(text, maxLength: maxLength);
    if (normal == null || kept.length == maxLines) {
      return null;
    }
    kept.add(normal);
  }
  return kept;
}

/// Whether there is anything to see in [text].
bool hasVisibleText(String text) => text.contains(_visible);

final _visible = RegExp(r'[\p{L}\p{N}\p{P}\p{S}]', unicode: true);

/// Control characters, line breaks, those that turn the text around, and those
/// that nobody sees. Joiners (U+200C and U+200D) are fine, because some names
/// and emoji need them, so two texts can still look the same.
final misleadingCharacters = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\u00ad\u061c\u115f\u1160\u200b\u200e\u200f'
  r'\u2028-\u202e\u2060-\u206f\u2800\u3164\ufeff\uffa0]',
);
