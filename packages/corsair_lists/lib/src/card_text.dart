import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// Why a line of a pasted list says nothing about a card.
enum UnreadReason {
  noNumber('no card number'),
  unknownCard('this card is not in the cards loaded now'),
  severalCards('more than one card in a line'),
  unclearCount('unclear how many copies'),
  tooMany('more than $maxListedCopies copies');

  const UnreadReason(this.text);

  /// The reason, for the player.
  final String text;
}

/// A line that [readCardText] could not use.
typedef UnreadLine = ({int number, String text, UnreadReason reason});

/// What a pasted list says.
@immutable
class CardText {
  /// Creates a [CardText].
  CardText({
    Map<String, int> copies = const {},
    List<UnreadLine> unread = const [],
  }) : copies = Map.unmodifiable(copies),
       unread = List.unmodifiable(unread);

  /// Copies of each card, by card ID, all higher than 0.
  final Map<String, int> copies;

  /// The lines that were left out.
  final List<UnreadLine> unread;
}

/// Reads a list of cards from [text], with one card in each line.
///
/// Each line needs the number of the card. How many copies there are can stand
/// before or after it, as in "4xEX01-001", "2 Captain Lyra (EX01-001)", or
/// "EX01-001, 3", and is 1 if it is missing. A table from a spreadsheet or
/// another app works too: if its first line names a column such as "Quantity",
/// that one counts, whatever other numbers there are.
///
/// Knows the cards of [catalog] and those that are in [lists] already.
CardText readCardText(
  String text, {
  required CardCatalog catalog,
  required CardLists lists,
}) {
  final copies = <String, int>{};
  final unread = <UnreadLine>[];
  _Table? table;
  var isFirst = true;

  String? known(String word) {
    final id = word.toUpperCase();
    return catalog[id]?.id ??
        (lists.counts.containsKey(id) ? id : null) ??
        // A printing that the cards don't have is still a copy of the card.
        (id.contains('_') ? catalog[normalizeBaseCardId(id)]?.id : null);
  }

  for (final (index, raw) in text.split(_lineEnd).indexed) {
    final line = raw.replaceAll(_dash, '-').trim();
    if (line.isEmpty || line.startsWith('//') || line.startsWith('#')) {
      continue;
    }
    void skip(UnreadReason reason) =>
        unread.add((number: index + 1, text: raw.trim(), reason: reason));

    final found = <String>{};
    final counts = <int>[];
    final rest = <String>[];
    for (final word in line.split(_gap)) {
      final joined = _countAndCard.firstMatch(word);
      if (known(word) case final id?) {
        found.add(id);
        rest.add('');
      } else if (joined != null && known(joined[2]!) != null) {
        found.add(known(joined[2]!)!);
        counts.add(_toInt(joined[1]!));
        rest.add('');
      } else {
        rest.add(word);
      }
    }
    // A table can name both the card and its printing.
    if (found.length > 1 &&
        found.map(normalizeBaseCardId).toSet().length == 1) {
      final printing = found.reduce((a, b) => b.length > a.length ? b : a);
      found
        ..clear()
        ..add(printing);
    }

    final other = _withoutName(
      rest.join(' '),
      found.length == 1 ? catalog[found.single]?.name : null,
    ).split(_gap);
    // Beside a card that is known, "EX-01" is its set and "Jan-24" a date.
    final number = found.isEmpty ? _cardNumber : _surelyCardNumber;
    final hasUnknown = other.any(
      (word) => number.hasMatch(_countAndCard.firstMatch(word)?[2] ?? word),
    );

    if (isFirst && found.isEmpty && !hasUnknown) {
      isFirst = false;
      table = _Table.of(raw);
      if (table != null) {
        continue;
      }
    }
    isFirst = false;
    if (found.length != 1 || hasUnknown) {
      skip(
        found.isNotEmpty
            ? .severalCards
            : hasUnknown
            ? .unknownCard
            : .noNumber,
      );
      continue;
    }
    final cardId = found.single;
    final count = table == null ? _countIn(other, counts) : table.countIn(raw);
    if (count == null) {
      skip(.unclearCount);
      continue;
    }
    final sum = (copies[cardId] ?? 0) + count;
    if (sum > maxListedCopies) {
      skip(.tooMany);
    } else if (sum > 0) {
      copies[cardId] = sum;
    }
  }
  return CardText(copies: copies, unread: unread);
}

/// The counts of [lists] that change if the player owns [copies] more, or, if
/// [replaces], exactly [copies] and no other card.
Map<String, CardCounts> ownedCounts(
  CardLists lists,
  Map<String, int> copies, {
  required bool replaces,
}) => {
  if (replaces)
    for (final MapEntry(:key, :value) in lists.counts.entries)
      if (value.owned > 0) key: value.copyWith(owned: 0),
  for (final MapEntry(:key, :value) in copies.entries)
    key: lists[key].copyWith(owned: value + (replaces ? 0 : lists[key].owned)),
};

final _lineEnd = RegExp(r'\r\n?|\n');
final _dash = RegExp('[\u2010-\u2013\u2212]');
final _gap = RegExp(r'[\s,;:|"()\[\]]+');
final _countAndCard = RegExp(r'^(\d+)[xX×](.+)$');
final _cardNumber = RegExp(r'^[A-Za-z]{1,6}\d{0,3}-\d{1,4}[A-Za-z]?(_\w+)?$');
final _surelyCardNumber = RegExp(
  r'^[A-Za-z]{1,6}\d{0,3}-\d{3,4}[A-Za-z]?(_\w+)?$',
);
final _times = RegExp(r'^(?:(\d+)[xX×]|[xX×](\d+))$');
final _whole = RegExp(r'^\d+$');
final _digit = RegExp(r'\d');
final _oddCount = RegExp(r'^(?:\W\d+|\w+[=*]\d+|\d+[A-Za-z.*]+)$');

/// Too many for any list if it is too long to be a number.
int _toInt(String digits) => int.tryParse(digits) ?? maxListedCopies + 1;

/// [text] without the [name] of its card, which can have a number in it.
String _withoutName(String text, String? name) {
  if (name == null) {
    return text;
  }
  final words = name.split(_gap).where((word) => word.isNotEmpty);
  return text.replaceFirst(
    RegExp(
      '(?<!\\w)${words.map(RegExp.escape).join(r'\s+')}(?!\\w)',
      caseSensitive: false,
    ),
    ' ',
  );
}

/// How many copies a line means, or `null` if that is unclear. [words] are
/// those besides the card, and [counts] what stood right before its number.
int? _countIn(List<String> words, List<int> counts) {
  final sure = [
    ...counts,
    for (final word in words)
      if (_times.firstMatch(word) case final match?)
        _toInt(match[1] ?? match[2]!),
  ];
  if (sure.isNotEmpty) {
    return sure.length == 1 ? sure.single : null;
  }
  final numbers = [...words.where(_whole.hasMatch)];
  // Without a number it is one copy, but not if the line has one in a form that
  // nobody knows, such as "4pcs".
  return switch (numbers) {
    [] => words.any(_digit.hasMatch) ? null : 1,
    [final number] => words.any(_oddCount.hasMatch) ? null : _toInt(number),
    _ => null,
  };
}

/// A table whose first line says in which column the copies are.
class _Table {
  const _Table(this._separator, this._column);

  static const _names = {
    'quantity',
    'total quantity',
    'qty',
    'count',
    'amount',
    'copies',
    'owned',
  };

  /// The table that begins with [line], or `null` if that names no column with
  /// copies.
  static _Table? of(String line) {
    for (final separator in const ['\t', ';', ',']) {
      final column = _fields(
        line,
        separator,
      ).indexWhere((field) => _names.contains(field.toLowerCase()));
      if (column >= 0 && line.contains(separator)) {
        return _Table(separator, column);
      }
    }
    return null;
  }

  final String _separator;
  final int _column;

  int? countIn(String line) {
    final field = _fields(line, _separator).elementAtOrNull(_column) ?? '';
    return _whole.hasMatch(field) ? _toInt(field) : null;
  }

  /// The fields of a line, which can have the separator inside of quotes.
  static List<String> _fields(String line, String separator) {
    final fields = <String>[];
    final field = StringBuffer();
    var isQuoted = false;
    for (final char in line.split('')) {
      if (char == '"') {
        isQuoted = !isQuoted;
      } else if (char == separator && !isQuoted) {
        fields.add(field.toString().trim());
        field.clear();
      } else {
        field.write(char);
      }
    }
    return fields..add(field.toString().trim());
  }
}
