import 'dart:math';

import 'package:meta/meta.dart';

import 'local_search_index.dart';
import 'note_block.dart';
import 'note_document.dart';
import 'search_text.dart';

/// The parts of one note that may answer a question.
@immutable
class const NoteExtract({
  required final NoteDocument note,

  /// The parts, in the order of the note, with a line of `…` where something
  /// was left out.
  required final String text,
});

/// Finds the parts of notes that may answer a question, on this device.
///
/// The search field wants every word as it was typed. A question has words that
/// no note has, and has others in another form, so here each one counts by how
/// rare it is, and a similar one counts too.
final class NoteRetriever {
  /// Creates a retriever.
  const NoteRetriever();

  static final _split = Expando<_SplitNote>();

  /// How much of the best score a part needs, so that the rest of the room is
  /// not filled with what only shares a common word.
  static const _least = 0.25;

  /// Returns the parts of [notes] that fit best to [question] and [moreWords],
  /// best note first. Together they have at most [maxLength] characters.
  ///
  /// A word in [moreWords] counts half: somebody guessed it. For
  /// [AiTrustTier.optInByokCloud], a note with `excludeFromCloudAi` is as good
  /// as not there.
  List<NoteExtract> find({
    required Iterable<NoteDocument> notes,
    required String question,
    required AiTrustTier trustTier,
    required int maxLength,
    Iterable<String> moreWords = const [],
  }) {
    final weights = <String, double>{
      for (final words in moreWords)
        for (final word in _wordsOf(words)) word: 0.5,
      for (final word in _wordsOf(question)) word: 1,
    };
    final split = [
      for (final note in notes)
        if (trustTier == .strictLocal || !note.excludeFromCloudAi)
          _split[note] ??= _SplitNote(note),
    ];
    for (final letter in weights.keys.where(_isLetter.hasMatch).toList()) {
      weights[letter] = weights[letter]! / 2;
    }
    final ranked = _rank(split, weights);
    if (ranked.isEmpty) {
      return const [];
    }

    var room = maxLength;
    final least = ranked.first.score * _least;
    final chosen = <_SplitNote, Set<int>>{};
    for (final (:note, :part, :score) in ranked) {
      // One more gap than parts can be in a note, without the ends of the outer
      // two.
      final length =
          note.parts[part].text.length +
          _gap.length +
          (chosen.containsKey(note) ? 0 : 1);
      if (score < least) {
        break;
      }
      if (length <= room) {
        room -= length;
        (chosen[note] ??= {}).add(part);
      }
    }
    return List.unmodifiable([
      for (final MapEntry(key: note, value: parts) in chosen.entries)
        NoteExtract(note: note.note, text: _join(note, parts)),
    ]);
  }

  static const _gap = '\n…\n';

  static String _join(_SplitNote note, Set<int> parts) {
    final text = StringBuffer();
    var next = 0;
    for (final part in parts.toList()..sort()) {
      final before = part != next
          ? _gap
          : part == 0
          ? ''
          : '\n';
      text.write('$before${note.parts[part].text}');
      next = part + 1;
    }
    if (next < note.parts.length) {
      text.write(_gap);
    }
    return text.toString().trim();
  }

  static List<({_SplitNote note, int part, double score})> _rank(
    List<_SplitNote> notes,
    Map<String, double> weights,
  ) {
    // How well each word of the notes fits to each word of the question.
    final fits = <String, Map<String, double>>{};
    double count(Map<String, int> words, String term) {
      var sum = 0.0;
      for (final MapEntry(key: word, value: times) in words.entries) {
        final fit = (fits[word] ??= {
          for (final term in weights.keys)
            if (_fit(term, word) case final fit when fit > 0) term: fit,
        })[term];
        if (fit != null) {
          sum += fit * times;
        }
      }
      return sum;
    }

    final found = [
      for (final note in notes)
        for (final (index, part) in note.parts.indexed)
          (
            note: note,
            part: index,
            counts: {
              for (final term in weights.keys)
                if (count(part.words, term) + 2 * count(note.heading, term)
                    case final sum when sum > 0)
                  term: sum,
            },
          ),
    ];
    final parts = {
      for (final term in weights.keys)
        term: found.where((part) => part.counts.containsKey(term)).length,
    };
    final ranked = [
      for (final (:note, :part, :counts) in found)
        if (counts.isNotEmpty)
          (
            note: note,
            part: part,
            score: [
              for (final MapEntry(key: term, value: times) in counts.entries)
                weights[term]! *
                    log(
                      1 +
                          (found.length - parts[term]! + 0.5) /
                              (parts[term]! + 0.5),
                    ) *
                    (times / (times + 1)),
            ].reduce((a, b) => a + b),
          ),
    ];
    return ranked..sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0
          ? byScore
          : a.note != b.note
          ? b.note.note.updatedAt.compareTo(a.note.note.updatedAt)
          : a.part.compareTo(b.part);
    });
  }

  /// How well a [word] of a note fits to a [term] of the question, from 0 to 1.
  static double _fit(String term, String word) {
    if (term == word) {
      return 1;
    }
    if (_digit.hasMatch(term)) {
      return 0; // Another number is another thing.
    }
    var same = 0;
    while (same < min(term.length, word.length) &&
        term.codeUnitAt(same) == word.codeUnitAt(same)) {
      same++;
    }
    final rest = max(term.length, word.length) - same;
    // Another ending, as in `cherry` and `cherries`.
    if (same >= 3 && rest <= 3 && same > rest) {
      return 0.7;
    }
    // A part of a longer word, as in `Kirschbaum`.
    return term.length >= 4 && word.contains(term) ? 0.5 : 0;
  }
}

/// The words of [text] as they are compared. A script without spaces between
/// words gives every two letters that stand together. Chinese characters also
/// count alone, because many a word is only one.
Iterable<String> _wordsOf(String text) sync* {
  for (final match in _word.allMatches(foldForSearch(text))) {
    final word = match[0]!;
    if (!_noSpaces.hasMatch(word)) {
      if (word.length > 1) {
        yield word;
      }
      continue;
    }
    final letters = [for (final rune in word.runes) String.fromCharCode(rune)];
    yield* letters.where(_isLetter.hasMatch);
    for (var i = 0; i + 1 < letters.length; i++) {
      yield letters[i] + letters[i + 1];
    }
  }
}

const _withoutSpaces =
    r'\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}ー\p{Script=Thai}'
    r'\p{Script=Lao}\p{Script=Khmer}\p{Script=Myanmar}';
final _noSpaces = RegExp('[$_withoutSpaces]', unicode: true);
final _digit = RegExp(r'\p{N}', unicode: true);
final _isLetter = RegExp(r'^\p{Script=Han}$', unicode: true);
final _word = RegExp(
  '[$_withoutSpaces]+|(?:(?![$_withoutSpaces])[\\p{L}\\p{M}\\p{N}])+',
  unicode: true,
);

/// A note in parts of a few sentences.
final class _SplitNote {
  _SplitNote(this.note)
    : heading = _count([note.title, ...note.tags].join(' ')),
      parts = _partsOf(note);

  static const _length = 600;

  final NoteDocument note;
  final Map<String, int> heading;

  /// At least one, so that a note with only a title can be found.
  final List<({String text, Map<String, int> words})> parts;

  static List<({String text, Map<String, int> words})> _partsOf(
    NoteDocument note,
  ) {
    final parts = <String>[];
    final part = StringBuffer();
    void close() {
      if (part.isNotEmpty) {
        parts.add('$part');
        part.clear();
      }
    }

    for (final line in _readableLines(note).expand(_cut)) {
      if (part.length + line.length > _length) {
        close();
      }
      if (part.isNotEmpty) {
        part.write('\n');
      }
      part.write(line);
    }
    close();
    return [
      for (final text in parts.isEmpty ? [''] : parts)
        (text: text, words: _count(text)),
    ];
  }

  /// Cuts a line that is longer than a part, where a word ends if possible.
  static Iterable<String> _cut(String line) sync* {
    var rest = line.trim();
    while (rest.length > _length) {
      final space = rest.lastIndexOf(' ', _length);
      var end = space > _length ~/ 2 ? space : _length;
      if (rest.codeUnitAt(end) & 0xFC00 == 0xDC00) {
        end--; // Not through a letter that takes two places.
      }
      yield rest.substring(0, end);
      rest = rest.substring(end).trim();
    }
    if (rest.isNotEmpty) {
      yield rest;
    }
  }

  static Map<String, int> _count(String text) {
    final counts = <String, int>{};
    for (final word in _wordsOf(text)) {
      counts.update(word, (count) => count + 1, ifAbsent: () => 1);
    }
    return counts;
  }
}

/// What [note] says, line by line, with what a reader sees in its form.
Iterable<String> _readableLines(NoteDocument note) sync* {
  for (final block in note.blocks) {
    final text = switch (block) {
      RichTextBlock(:final text, style: .checklist, :final checked) =>
        '[${checked ?? false ? 'x' : ' '}] $text',
      RichTextBlock(:final text) => text,
      NoteLinkBlock(:final alias) => alias ?? '',
      WebEmbedBlock(:final title, :final url) => '${title ?? ''} ($url)',
      ScriptBlock(:final title, :final source) => '${title ?? ''}\n$source',
      A2uiBlock(:final prompt) => prompt ?? '',
    };
    yield* text.split('\n');
  }
}
