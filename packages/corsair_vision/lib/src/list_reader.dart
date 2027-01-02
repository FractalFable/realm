import 'dart:math' as math;

import 'line_reader.dart';
import 'raster.dart';

/// A card that a list may name.
typedef KnownCard = ({String id, String name});

/// A card on a list, and how many copies of it. `others` are cards that it may
/// be instead. Without `isSure` or `areCopiesSure`, a person should have a look.
typedef ListedCard = ({
  String cardId,
  int copies,
  bool isSure,
  bool areCopiesSure,
  List<String> others,
  Area area,
});

/// Letters and digits that look alike count as the same.
String plainText(String text) {
  final plain = StringBuffer();
  for (final letter in text.toUpperCase().split('')) {
    plain.write(switch (letter) {
      'O' || 'Q' || 'D' => '0',
      'I' || 'L' || '!' || '[' || ']' => '1',
      'S' => '5',
      'B' => '8',
      'Z' => '2',
      'G' => '6',
      _ when _isLetter(letter) => letter,
      _ => '',
    });
  }
  return plain.toString();
}

bool _isLetter(String letter) {
  final code = letter.codeUnitAt(0);
  return code >= 48 && code <= 57 || code >= 65 && code <= 90;
}

/// Finds the cards of a deck in the lines of a list, which may name them by
/// number, by name, or both.
class ListReader {
  ListReader(Iterable<KnownCard> cards) {
    for (final (:id, :name) in cards) {
      final plain = _plain(id);
      _byNumber[plain] = id;
      _byName.putIfAbsent(_plain(name), () => []).add(id);
      _nameOf[id] = _plain(name);
      _longest = math.max(_longest, plain.length);
    }
  }

  final Map<String, String> _byNumber = {};
  final Map<String, List<String>> _byName = {};
  final Map<String, String> _nameOf = {};
  int _longest = 0;

  /// More copies than this are some other number.
  static const _mostCopies = 50;

  /// How certain the letters of a line have to be on average for it to be sure.
  static const _sureLine = 0.9;

  static String _plain(String text) => plainText(text);

  /// The cards in [lines], from top to bottom, each one once.
  List<ListedCard> read(List<TextLine> lines) {
    final parts = <_Part>[];
    for (final line in lines) {
      if (line.text.isNotEmpty && line.certainty > 0.6) {
        parts.addAll(_partsOf(line));
      }
    }
    var cards = [...parts.whereType<_Card>()];
    final hasNumbers = cards.where((card) => !card.isByName).length;
    // Beside numbers, a name alone is most likely only the name of a card whose
    // number stands elsewhere.
    if (hasNumbers >= 3) {
      cards = [
        for (final card in cards)
          if (!card.isByName) card,
      ];
    }
    final counts = [...parts.whereType<_Count>()];
    final copies = _copiesOf(cards, counts);
    final byId = <String, ListedCard>{};
    for (final (i, card) in cards.indexed) {
      if (_isRepeated(i, cards, copies)) continue;
      // The same name again is most likely another card with that name.
      final id = card.isByName
          ? [
              card.id,
              ...card.others,
            ].firstWhere((id) => !byId.containsKey(id), orElse: () => card.id)
          : card.id;
      final before = byId[id];
      final count = copies[i];
      byId[id] = (
        cardId: id,
        copies: (before?.copies ?? 0) + (count?.copies ?? 1),
        isSure: card.isSure && (before?.isSure ?? true),
        areCopiesSure:
            (count?.isSure ?? false) && (before?.areCopiesSure ?? true),
        others: [
          for (final other in [card.id, ...card.others])
            if (other != id) other,
        ],
        area: before?.area ?? card.area,
      );
    }
    return [...byId.values];
  }

  /// Whether card [i] stands in its row once more, with the number for both of
  /// them there. If neither has one, the first counts.
  static bool _isRepeated(int i, List<_Card> cards, List<_Count?> copies) {
    final card = cards[i];
    if (card.isByName || copies[i] != null) return false;
    return cards.indexed.any((entry) {
      final (at, other) = entry;
      return at != i &&
          other.id == card.id &&
          (copies[at] != null || at < i) &&
          _offBetween(other.area, card.area) < card.area.height * 0.5;
    });
  }

  /// For each of [cards], the number that stands before it, or behind it if that
  /// is where most of them are.
  static List<_Count?> _copiesOf(List<_Card> cards, List<_Count> counts) {
    List<_Count?> on({required bool isLeft}) => [
      for (final card in cards) _nearest(card, cards, counts, isLeft: isLeft),
    ];
    final left = on(isLeft: true);
    final right = on(isLeft: false);
    int found(List<_Count?> copies) => copies.nonNulls.length;
    final near = found(right) > found(left) ? right : left;
    final column = _inColumn(cards, counts);
    final copies = [
      for (var i = 0; i < cards.length; i++) column?[i] ?? near[i],
    ];
    // Each number belongs to one card, the one that is most in line with it.
    final owners = <_Count, int>{};
    for (final (i, count) in copies.indexed) {
      if (count == null) continue;
      double offOf(int card) => _offBetween(cards[card].area, count.area);
      final owner = owners[count];
      if (owner == null || offOf(i) < offOf(owner)) owners[count] = i;
    }
    return [
      for (final (i, count) in copies.indexed)
        if (owners[count] == i) count else null,
    ];
  }

  /// How much higher or lower one of these stands than the other.
  static double _offBetween(Area a, Area b) =>
      (a.top + a.height / 2 - b.top - b.height / 2).abs();

  /// The numbers that stand as far from the start of each card as from that of
  /// the others, such as in a column of a table, or `null` if few do.
  static List<_Count?>? _inColumn(List<_Card> cards, List<_Count> counts) {
    double middle(Area area) => area.left + area.width / 2;
    final pairs = [
      for (final (i, card) in cards.indexed)
        for (final count in counts)
          if (_offBetween(count.area, card.area) < card.area.height * 0.5)
            (card: i, away: middle(count.area) - card.area.left, count: count),
    ];
    List<_Count?>? best;
    var most = math.max<double>(2, cards.length * 0.7);
    for (final (card: _, :away, count: _) in pairs) {
      final copies = List<_Count?>.filled(cards.length, null);
      final nearest = List.filled(cards.length, double.infinity);
      for (final pair in pairs) {
        final off = (pair.away - away).abs();
        if (off < cards[pair.card].area.height && off < nearest[pair.card]) {
          nearest[pair.card] = off;
          copies[pair.card] = pair.count;
        }
      }
      final found = copies.nonNulls.length.toDouble();
      if (found > most) {
        most = found;
        best = copies;
      }
    }
    return best;
  }

  static _Count? _nearest(
    _Card card,
    List<_Card> cards,
    List<_Count> counts, {
    required bool isLeft,
  }) {
    double gapTo(_Part part) => isLeft
        ? card.area.left - part.area.right
        : part.area.left - card.area.right;
    _Count? best;
    var least = double.infinity;
    for (final count in counts) {
      final gap = gapTo(count);
      // In a table, the number may stand between two lines.
      final off = _offBetween(count.area, card.area);
      if (gap < -card.area.height || off > card.area.height * 1.6) continue;
      // One in the same line comes first.
      final far = gap + (off > card.area.height * 0.5 ? off * 40 : 0);
      if (far >= least) continue;
      final isOfAnother = cards.any((other) {
        final between = gapTo(other);
        return !identical(other, card) &&
            between > -card.area.height &&
            between < gap &&
            (other.area.top - count.area.top).abs() < card.area.height * 0.8;
      });
      if (isOfAnother) continue;
      best = count;
      least = far;
    }
    return best;
  }

  Iterable<_Part> _partsOf(TextLine line) sync* {
    var text = line.text;
    final area = line.area;
    final isCertain = line.certainty > _sureLine;
    Area at(int start, int end) => Area(
      area.left + area.width * start / line.text.length,
      area.top,
      area.width * (end - start) / line.text.length,
      area.height,
    );
    final numbers = _numbersIn(text);
    var from = 0;
    for (final (:start, :end, :id, :isSure) in numbers) {
      yield* _countsIn(text, from, start, at, isSure: isCertain);
      from = end;
      yield _Card(at(start, end), id, isSure: isSure && isCertain);
    }
    yield* _countsIn(text, from, text.length, at, isSure: isCertain);
    if (numbers.isNotEmpty) return;
    text = text
        .replaceFirst(RegExp(r'^[#(]?[X×]? ?\d{1,2} ?[X×)]? '), '')
        .replaceFirst(RegExp(r' [(]?[X×]? ?\d{1,2} ?[X×)]?$'), '');
    if (_named(text) case (final ids, final isExact)?) {
      yield _Card(
        area,
        ids.first,
        isSure: isCertain && isExact && ids.length == 1,
        isByName: true,
        others: ids.sublist(1),
      );
    }
  }

  /// The cards that [text] names, and whether it is spelled the same.
  (List<String>, bool)? _named(String text) {
    final plain = _plain(text);
    if (plain.length < 3) return null;
    if (_byName[plain] case final ids?) return (ids, true);
    if (plain.length < 5) return null;
    List<String>? best;
    var least = plain.length ~/ 5 + 1;
    for (final MapEntry(key: name, value: ids) in _byName.entries) {
      if ((name.length - plain.length).abs() >= least) continue;
      final off = _changes(plain, name, least);
      if (off < least) {
        least = off;
        best = ids;
      }
    }
    return best == null ? null : (best, false);
  }

  static final _dash = RegExp('[-.:]');

  /// Where [text] has the number of a card.
  List<({int start, int end, String id, bool isSure})> _numbersIn(String text) {
    final found = <({int start, int end, String id, bool isSure})>[];
    for (final dash in _dash.allMatches(text)) {
      final from = found.isEmpty ? 0 : found.last.end;
      ({int start, int end, String id, bool isSure})? best;
      var rest = 0;
      // What belongs to the number is not always clear, as in "4XEX01-001".
      for (var start = dash.start - 1; start >= from; start--) {
        if (dash.start - start > _longest + 1) break;
        for (var end = text.length; end > dash.end; end--) {
          if (end - start > _longest + 3) continue;
          final plain = _plain(text.substring(start, end));
          final id = _byNumber[plain];
          if (id == null) continue;
          // The dash has to be where it is in the number.
          final head = _plain(text.substring(start, dash.start)).length;
          if (id.indexOf('-') != head) continue;
          final more = _digitsAfter(text, end);
          if (best == null ||
              more < rest ||
              more == rest && start < best.start) {
            rest = more;
            best = (start: start, end: end, id: id, isSure: more == 0);
          }
        }
      }
      best ??= _almost(text, dash, from);
      if (best != null) found.add(best);
    }
    return found;
  }

  static int _digitsAfter(String text, int end) {
    var count = 0;
    while (end + count < text.length &&
        RegExp(r'\d').hasMatch(text[end + count])) {
      count++;
    }
    return count;
  }

  /// A number with one wrong sign around [dash].
  ({int start, int end, String id, bool isSure})? _almost(
    String text,
    Match dash,
    int from,
  ) {
    var end = dash.end;
    while (end < text.length && end - dash.end < 4 && _isLetter(text[end])) {
      end++;
    }
    var start = dash.start;
    while (start > from &&
        dash.start - start < 4 &&
        _isLetter(text[start - 1])) {
      start--;
    }
    if (end - dash.end < 2 || start == dash.start) return null;
    final behind = _plain(text.substring(dash.end, end));
    String? best;
    var bestStart = start;
    for (var s = start; s < dash.start; s++) {
      final plain = _plain(text.substring(s, dash.start)) + behind;
      // Of two letters, one wrong one leaves too little.
      if (plain.length < 5) continue;
      for (final MapEntry(key: number, value: id) in _byNumber.entries) {
        if ((number.length - plain.length).abs() < 2 &&
            _changes(number, plain, 2) < 2 &&
            (best == null || _nameFits(text, id) && !_nameFits(text, best))) {
          best = id;
          bestStart = s;
        }
      }
    }
    return best == null
        ? null
        : (start: bestStart, end: end, id: best, isSure: false);
  }

  bool _nameFits(String text, String id) =>
      _plain(text).contains(_nameOf[id] ?? '-');

  /// How many signs have to change to get from [a] to [b], or [most].
  static int _changes(String a, String b, int most) {
    var last = [for (var i = 0; i <= b.length; i++) i];
    for (var i = 1; i <= a.length; i++) {
      final row = [i];
      var least = i;
      for (var j = 1; j <= b.length; j++) {
        final same = last[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
        final value = math.min(same, math.min(last[j], row[j - 1]) + 1);
        row.add(value);
        if (value < least) least = value;
      }
      if (least >= most) return most;
      last = row;
    }
    return math.min(last.last, most);
  }

  static final _count = RegExp(
    r'(?:^|[ (\[#])(?:[X×] ?(\d{1,2})|(\d{1,2}) ?[X×]?)(?=$|[ )\],:.-])',
  );

  /// Numbers of copies at the start and at the end of a part of [text].
  static Iterable<_Count> _countsIn(
    String text,
    int start,
    int end,
    Area Function(int start, int end) at, {
    required bool isSure,
  }) sync* {
    final part = text.substring(start, end).trimRight();
    bool hasX(Match match) => match[0]!.contains(RegExp('[X×]'));
    final all = [..._count.allMatches(part)];
    // In "4X MARK 3", the 3 belongs to the name.
    final marked = [...all.where(hasX)];
    for (final match in marked.isEmpty ? all : marked) {
      final copies = int.parse(match[1] ?? match[2]!);
      final isMarked = hasX(match);
      final isAtEdge =
          part.substring(0, match.start).trim().isEmpty ||
          part.substring(match.end).replaceAll(RegExp(r'[)\] ]'), '').isEmpty;
      if (copies > 0 && copies <= _mostCopies && (isMarked || isAtEdge)) {
        yield _Count(
          at(start + match.start, start + match.end),
          copies,
          isSure: isSure,
        );
      }
    }
  }
}

sealed class _Part(final Area area);

class _Count(super.area, final int copies, {required final bool isSure})
    extends _Part;

class _Card(
  super.area,
  final String id, {
  required final bool isSure,
  final bool isByName = false,
  final List<String> others = const [],
}) extends _Part;
