import 'package:meta/meta.dart';

/// What the search takes for the same letter, such as `č` for `c`. Upper case
/// and separate accents are not here: [_foldRune] takes care of them.
const _lettersByBase = {
  '"': '“”„',
  "'": '’‘',
  'a': 'àáâãäåāăąǎǟǡǻȁȃȧḁạảấầẩẫậắằẳẵặ',
  'ae': 'æǣǽ',
  'b': 'ḃḅḇ',
  'c': 'çćĉċčḉ',
  'd': 'ďḋḍḏḑḓđð',
  'e': 'èéêëēĕėęěȅȇȩḕḗḙḛḝẹẻẽếềểễệ',
  'f': 'ḟ',
  'g': 'ĝğġģǧǵḡ',
  'h': 'ĥȟḣḥḧḩḫẖħ',
  'i': 'ìíîïĩīĭįǐȉȋḭḯỉịı',
  'j': 'ĵǰ',
  'k': 'ķǩḱḳḵĸ',
  'l': 'ĺļľḷḹḻḽłŀ',
  'm': 'ḿṁṃ',
  'n': 'ñńņňǹṅṇṉṋŋ',
  'o': 'òóôõöōŏőơǒǫǭȍȏȫȭȯȱṍṏṑṓọỏốồổỗộớờởỡợøǿ',
  'oe': 'œ',
  'p': 'ṕṗ',
  'r': 'ŕŗřȑȓṙṛṝṟ',
  's': 'śŝşšșṡṣṥṧṩ',
  'ss': 'ß',
  't': 'ţťțṫṭṯṱẗŧ',
  'th': 'þ',
  'u': 'ùúûüũūŭůűųưǔǖǘǚǜȕȗṳṵṷṹṻụủứừửữự',
  'v': 'ṽṿ',
  'w': 'ŵẁẃẅẇẉẘ',
  'x': 'ẋẍ',
  'y': 'ýÿŷȳẏẙỳỵỷỹ',
  'z': 'źżžẑẓẕ',
  'α': 'ά',
  'ε': 'έ',
  'η': 'ή',
  'ι': 'ΐίϊ',
  'ο': 'ό',
  'σ': 'ς',
  'υ': 'ΰϋύ',
  'ω': 'ώ',
  'а': 'ӑӓ',
  'г': 'ѓ',
  'е': 'ѐёӗ',
  'ж': 'ӂӝ',
  'з': 'ӟ',
  'и': 'йѝӣӥ',
  'к': 'ќ',
  'о': 'ӧ',
  'у': 'ўӯӱӳ',
  'ч': 'ӵ',
  'ы': 'ӹ',
  'э': 'ӭ',
  'і': 'ї',
  'ә': 'ӛ',
  'ө': 'ӫ',
};

final Map<int, String> _baseByLetter = {
  for (final MapEntry(key: base, value: letters) in _lettersByBase.entries)
    for (final letter in letters.runes) letter: base,
};

/// Returns [rune] in lower case and without accents. That may be more than one
/// letter, or none for an accent that stands on its own.
String _foldRune(int rune) {
  if (rune < 0x80) {
    return String.fromCharCode(
      rune >= 0x41 && rune <= 0x5A ? rune + 0x20 : rune,
    );
  }
  if (rune >= 0x300 && rune <= 0x36F) {
    return '';
  }
  // Only the first, because `İ` becomes an `i` and a dot that stands alone.
  final lower = String.fromCharCode(rune).toLowerCase().runes.first;
  return _baseByLetter[lower] ?? String.fromCharCode(lower);
}

/// Returns [text] as the search compares it: without upper case and accents, so
/// that `cesnja` finds `Češnja`.
String foldForSearch(String text) {
  final folded = StringBuffer();
  for (final rune in text.runes) {
    folded.write(_foldRune(rune));
  }
  return folded.toString();
}

/// Returns the folded words of [query]. Everything between two spaces is one
/// word, so that `C++` and `e-mail` can be found too.
Set<String> searchTermsOf(String query) => {
  for (final word in query.split(RegExp(r'\s+')))
    if (foldForSearch(word) case final term when term.isNotEmpty) term,
};

/// A part of a text, from `start` up to but not including `end`.
typedef TextMatch = ({int start, int end});

/// Returns where the folded [terms] are in [text], in order and without
/// overlaps.
List<TextMatch> findSearchTerms(String text, Set<String> terms) {
  // Folding can change the length, so remember where each letter was.
  final folded = StringBuffer();
  final starts = <int>[];
  var offset = 0;
  for (final rune in text.runes) {
    final letters = _foldRune(rune);
    folded.write(letters);
    for (var i = 0; i < letters.length; i++) {
      starts.add(offset);
    }
    offset += rune > 0xFFFF ? 2 : 1;
  }
  starts.add(text.length);

  final haystack = folded.toString();
  final found = <TextMatch>[];
  for (final term in terms) {
    if (term.isEmpty) {
      continue;
    }
    var at = haystack.indexOf(term);
    while (at >= 0) {
      var end = at + term.length;
      // Half of a letter such as `ß` cannot be marked.
      while (starts[end] == starts[at + term.length - 1]) {
        end++;
      }
      found.add((start: starts[at], end: starts[end]));
      at = haystack.indexOf(term, at + term.length);
    }
  }
  found.sort((a, b) => a.start.compareTo(b.start));

  final merged = <TextMatch>[];
  for (final match in found) {
    if (merged.isNotEmpty && match.start <= merged.last.end) {
      final last = merged.removeLast();
      merged.add((
        start: last.start,
        end: match.end > last.end ? match.end : last.end,
      ));
    } else {
      merged.add(match);
    }
  }
  return List.unmodifiable(merged);
}

/// The piece of a note that shows why the search found it.
@immutable
final class NoteExcerpt {
  NoteExcerpt._(this.text, this.matches);

  factory NoteExcerpt._around(String line, Set<String> terms) {
    final first = findSearchTerms(line, terms).first.start;
    var start = 0;
    if (first > _before) {
      final space = line.indexOf(' ', first - _before);
      start = space >= 0 && space < first
          ? space + 1
          : _wholeLetter(line, first - _before);
    }
    final end = line.length - start > _length
        ? _wholeLetter(line, start + _length)
        : line.length;
    final text =
        '${start > 0 ? '…' : ''}${line.substring(start, end)}'
        '${end < line.length ? '…' : ''}';
    return NoteExcerpt._(text, findSearchTerms(text, terms));
  }

  /// Cuts out of `lines` the place with the most of the folded `terms`.
  /// Returns `null` if none of them is there.
  static NoteExcerpt? find(Iterable<String> lines, Set<String> terms) {
    String? best;
    var bestCount = 0;
    for (final line in lines) {
      final folded = foldForSearch(line);
      final count = terms.where(folded.contains).length;
      if (count > bestCount) {
        best = line.trim();
        bestCount = count;
      }
      if (count == terms.length) {
        break;
      }
    }
    return best == null ? null : NoteExcerpt._around(best, terms);
  }

  /// How much of the line stays in front of the first match. It has to be on
  /// the screen, also on a small phone.
  static const _before = 24;
  static const _length = 200;

  /// Moves [index] out of the middle of a letter that takes two places.
  static int _wholeLetter(String text, int index) =>
      text.codeUnitAt(index) & 0xFC00 == 0xDC00 ? index + 1 : index;

  /// One line, with `…` where something was left out.
  final String text;

  /// Where the words are in [text].
  final List<TextMatch> matches;
}
