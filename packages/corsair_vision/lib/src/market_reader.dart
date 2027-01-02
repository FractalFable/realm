import 'dart:math' as math;

import 'line_finder.dart';
import 'line_reader.dart';
import 'list_reader.dart' show KnownCard, plainText;
import 'market_page.dart';
import 'raster.dart';

/// Text in a picture, and in which reading of it that was found.
typedef MarketLine = ({String text, Area area, int reading});

typedef _Named = ({
  String name,
  String? id,
  int? version,
  bool isVersionUnclear,
});

/// Reads screenshots of orders and wants lists on Cardmarket.
///
/// A picture is read in three sizes, because each size hides other letters. An
/// order has the number of a card twice in each row, and so the copies. The name
/// has to fit the number. What does not agree is a doubt, never a guess.
class MarketReader {
  MarketReader(Iterable<KnownCard> cards) {
    for (final (:id, :name) in cards) {
      _byNumber[plainText(id)] = id;
      _names[id] = plainText(name);
    }
  }

  /// A picture should be no longer than this.
  static const longestSide = 6000;

  final Map<String, String> _byNumber = {};
  final Map<String, String> _names = {};

  /// What [picture] shows, or `null` if that is neither an order nor a list.
  MarketPage? read(Raster picture) {
    final first = _linesOf(picture, 1, 0);
    final heights = [
      for (final line in first)
        if (line.text.length > 4) line.area.height,
    ]..sort();
    final high = heights.isEmpty ? 0.0 : heights[heights.length ~/ 2];
    // On a screen with more pixels for each letter, smaller is better.
    final factors = high > 22 ? [14 / high, 20 / high] : const [1.5, 2.0];
    return readLines([
      ...first,
      for (final (i, factor) in factors.indexed)
        ..._linesOf(picture, factor, i + 1),
    ]);
  }

  static List<MarketLine> _linesOf(Raster picture, double factor, int reading) {
    final sized = picture.grayTimes(factor).withoutRules();
    return [
      // The finder gives up when a picture has too many lines, so a long one is
      // read in parts. They overlap, and each line counts where its middle is.
      for (var top = 0; top < sized.height; top += _part)
        ..._linesIn(sized, top, factor, reading),
    ];
  }

  static const _part = 1500;
  static const _overlap = 100;

  static List<MarketLine> _linesIn(
    Raster sized,
    int top,
    double factor,
    int reading,
  ) {
    final from = math.max(0, top - _overlap);
    final part = sized.rows(
      from,
      math.min(sized.height, top + _part + _overlap),
    );
    final reader = LineReader(part);
    final lines = <MarketLine>[];
    // A row has about ten parts.
    for (final found in LineFinder(
      part,
      mostLines: 1600,
      longest: 8000,
    ).find()) {
      final middle = _middle(found) + from;
      if (middle < top || middle >= top + _part) continue;
      final (:text, :certainty, area: _) = reader.read(found);
      if (text.isEmpty || certainty <= 0.6) continue;
      lines.add((
        text: text,
        area: Area(
          found.left,
          found.top + from,
          found.width,
          found.height,
        ).scaled(1 / factor),
        reading: reading,
      ));
    }
    return lines;
  }

  /// What a picture with [lines] shows. See [read].
  MarketPage? readLines(List<MarketLine> lines) {
    List<int> stated(RegExp pattern) => [
      for (final line in lines)
        if (pattern.firstMatch(line.text) case final match?)
          int.parse(match[1]!),
    ];
    final statedWants = stated(_wants);
    // The names of the columns stand there, even if the size is cut off.
    final isWants =
        statedWants.isNotEmpty ||
        lines.any((line) => line.text.startsWith('BUY PRICE'));
    if (!isWants) {
      final copies = _beside(
        lines,
        'CONTENTS',
        _articles,
        (match) => int.parse(match[1]!),
      );
      final cents = _beside(lines, 'ARTICLE VALUE', _price, _centsOf);
      final isStart = copies.isNotEmpty || cents.isNotEmpty;
      final rows = _orderRows(lines);
      if (isStart ||
          rows.any((row) => row.cardId != null && row.cents != null)) {
        return MarketPage(
          kind: .order,
          isStart: isStart,
          rows: rows,
          statedCopies: _agreed(copies),
          statedCents: _agreed(cents),
        );
      }
    }
    final rows = _wantRows(lines);
    if (!isWants && rows.every((row) => row.cardId == null)) return null;
    return MarketPage(
      kind: .wants,
      isStart: isWants,
      rows: rows,
      statedCopies: _agreed(stated(_wantedCards)),
      statedRows: _agreed(statedWants),
    );
  }

  static final _articles = RegExp(r'^(\d+) ?ARTIC');
  static final _wants = RegExp(r'^(\d+) ?WANTS?\b');
  static final _wantedCards = RegExp(r'^(?:\d+ ?WANTS? ?\W? ?)?(\d+) ?CARDS?$');

  /// The sign for euros looks like a 6 or an E to the reader. From a thousand on,
  /// there are two points.
  static final _price = RegExp(
    r'^(\d{1,3}(?:[.,]\d{3})+|\d+) ?[.,] ?(\d\d)(?!\d\d|\d?[.,]\d)|'
    r'^(\d+)(\d\d) ',
  );

  /// Such as "2 X", with what the reader makes of the camera before it.
  static final _copies = RegExp(
    r'^\D{0,3}?\d?\D{0,2}?\b(\d{1,3}) ?[X×](?: |$)',
  );
  static final _whole = RegExp(r'^\d{1,3}$');
  static final _threeDigits = RegExp(r'^\d{3}$');

  /// The reader may take "#" for another sign.
  static final _infoStart = RegExp('^(?:#|[+×] ?[0O])');
  static final _bracket = RegExp(r'\(([^()]*)\)');
  static final _openBracket = RegExp(r'^ ?\(');
  static final _numberLike = RegExp(r'^[0-9A-Z]{1,5}\d{3}$');
  static final _amount = RegExp(r'\d ?[.,] ?\d');
  static final _version = RegExp(r'^ ?\(V ?\.? ?(\d+)\)');

  static int _centsOf(Match m) =>
      int.parse((m[1] ?? m[3]!).replaceAll(RegExp('[.,]'), '')) * 100 +
      int.parse(m[2] ?? m[4]!);

  static double _middle(Area area) => area.top + area.height / 2;
  static double _center(Area area) => area.left + area.width / 2;

  /// What stands to the right of [label].
  static List<int> _beside(
    List<MarketLine> lines,
    String label,
    RegExp pattern,
    int Function(Match) valueOf,
  ) => [
    for (final head in lines)
      if (head.text == label)
        for (final line in lines)
          if (line.reading == head.reading &&
              line.area.left > head.area.right &&
              (_middle(line.area) - _middle(head.area)).abs() <
                  head.area.height * 0.5)
            if (pattern.firstMatch(line.text) case final match?) valueOf(match),
  ];

  /// What most of [values] say, or `null` if they do not agree.
  static int? _agreed(List<int> values) {
    final best = _vote(values).$1;
    final votes = values.where((value) => value == best).length;
    return votes * 2 > values.length ? best : null;
  }

  /// The most frequent one of [values], and whether there is no other.
  static (T?, bool) _vote<T>(List<T> values) {
    final counts = <T, int>{};
    for (final value in values) {
      counts[value] = (counts[value] ?? 0) + 1;
    }
    T? best;
    for (final MapEntry(:key, :value) in counts.entries) {
      if (best == null || value > counts[best]!) best = key;
    }
    return (best, counts.length == 1);
  }

  /// One of [areas] for each row, from top to bottom.
  static List<Area> _startsOf(Iterable<Area> areas) {
    final starts = <Area>[];
    for (final area in areas) {
      if (starts.every(
        (other) =>
            (_middle(other) - _middle(area)).abs() >
            math.max(other.height, area.height) * 0.7,
      )) {
        starts.add(area);
      }
    }
    return starts..sort((a, b) => a.top.compareTo(b.top));
  }

  /// Which of [lines] stand in the same row as each of [starts]. They may be a
  /// little higher or lower, because long names take two lines.
  static List<List<MarketLine>> _rowsAt(
    List<Area> starts,
    Iterable<MarketLine> lines,
    double reach,
  ) {
    final rows = [for (final _ in starts) <MarketLine>[]];
    for (final line in lines) {
      var best = -1;
      var least = double.infinity;
      for (final (i, start) in starts.indexed) {
        final off = (_middle(line.area) - _middle(start)).abs();
        if (off < start.height * reach && off < least) {
          best = i;
          least = off;
        }
      }
      if (best >= 0) rows[best].add(line);
    }
    return rows;
  }

  List<MarketRow> _orderRows(List<MarketLine> lines) {
    final starts = _startsOf([
      for (final line in lines)
        if (_copies.hasMatch(line.text)) line.area,
    ]);
    final placed = _rowsAt(starts, lines, 1.1);
    // A row whose copies could not be read must not just be missing.
    final used = {for (final row in placed) ...row};
    final rest = [
      for (final line in lines)
        if (!used.contains(line)) line,
    ];
    return [
      for (final row in placed.followedBy(
        _rowsAt(_startsOf(_numbered(rest)), rest, 1.1),
      ))
        _orderRow(row),
    ]..sort(_byPlace);
  }

  static int _byPlace(MarketRow a, MarketRow b) =>
      (a.area?.top ?? 0).compareTo(b.area?.top ?? 0);

  /// Where the number of a card stands in [lines], also of an unknown one.
  static Iterable<Area> _numbered(Iterable<MarketLine> lines) => [
    for (final line in lines)
      if (_bracket
          .allMatches(line.text)
          .any(
            (match) =>
                _numberLike.hasMatch(plainText(match[1]!)) &&
                !_amount.hasMatch(match[1]!),
          ))
        line.area,
  ];

  MarketRow _orderRow(List<MarketLine> row) {
    final numbers = <String>[];
    final names = <_Named>[];
    final copiesBefore = <int>[];
    final copiesBehind = <int>[];
    final prices = <int>[];
    final shown = <Area>[];
    for (final reading in {for (final line in row) line.reading}) {
      final lines = [
        for (final line in row)
          if (line.reading == reading) line,
      ];
      final price = lines
          .where((line) => _price.hasMatch(line.text))
          .fold<MarketLine?>(
            null,
            (last, line) =>
                last == null || line.area.left > last.area.left ? line : last,
          );
      final end = price?.area.left ?? double.infinity;
      // The copies stand before the name, and behind the price once more.
      copiesBefore.addAll([
        for (final line in lines)
          if (_copies.firstMatch(line.text) case final match?)
            int.parse(match[1]!),
      ]);
      // The bin comes after them, and can look like a number too.
      if (price != null) {
        final numbers = [
          for (final line in lines)
            if (line.area.left > price.area.right && _whole.hasMatch(line.text))
              line,
        ]..sort((a, b) => a.area.left.compareTo(b.area.left));
        copiesBehind.addAll(
          numbers.take(1).map((line) => int.parse(line.text)),
        );
      }
      if (price != null) prices.add(_centsOf(_price.firstMatch(price.text)!));

      final infoLeft = lines
          .where((line) => _infoStart.hasMatch(line.text))
          .fold(
            double.infinity,
            (left, line) => math.min(left, line.area.left),
          );
      final info = <MarketLine>[];
      final named = <MarketLine>[];
      for (final line in lines) {
        if (line.area.right >= end) continue;
        (line.area.left < infoLeft ? named : info).add(line);
      }
      shown.addAll(named.map((line) => line.area));
      if (_numberInInfo(info) case final id?) numbers.add(id);
      if (_nameIn(named) case final read?) names.add(read);
    }
    final (cents, isOnePrice) = _vote(prices);
    // Nobody orders 0 copies: that is the arrow beside them.
    bool isCount(int count) => count > 0;
    return _rowOf(
      numbers: numbers,
      names: names,
      copiesRead: [...copiesBefore, ...copiesBehind].where(isCount).toList(),
      isSureOfCopies: copiesBefore.where(isCount).any(copiesBehind.contains),
      cents: cents,
      doubts: {if (!isOnePrice || prices.length < 2) .price},
      shown: shown,
    );
  }

  List<MarketRow> _wantRows(List<MarketLine> lines) {
    // The names are between these edges. The copies stand before them.
    var left = double.infinity;
    var right = 0.0;
    for (final area in _numbered(lines)) {
      left = math.min(left, area.left);
      right = math.max(right, area.right);
    }
    final counts = [
      for (final line in lines)
        if (_whole.hasMatch(line.text) && line.area.right < left) line,
    ]..sort((a, b) => _center(a.area).compareTo(_center(b.area)));
    // They are in one column. A number elsewhere is some sign read wrong.
    if (counts.isNotEmpty) {
      final middle = _center(counts[counts.length ~/ 2].area);
      counts.removeWhere(
        (line) => (_center(line.area) - middle).abs() > line.area.height,
      );
    }
    final named = [
      for (final line in lines)
        if (line.area.left < right && line.area.right > left) line,
    ];
    final starts = _startsOf([for (final line in counts) line.area]);
    final placed = _rowsAt(starts, named, 1.8);
    final copies = _rowsAt(starts, counts, 1);
    final rows = [
      for (final (i, row) in placed.indexed)
        _wantRow(row, [for (final line in copies[i]) int.parse(line.text)]),
    ];

    // A card whose copies could not be read must not just be missing.
    final used = {for (final row in placed) ...row};
    final rest = [
      for (final line in named)
        if (!used.contains(line)) line,
    ];
    for (final row in _rowsAt(_startsOf(_numbered(rest)), rest, 1.8)) {
      rows.add(_wantRow(row, const []));
    }
    return rows..sort(_byPlace);
  }

  MarketRow _wantRow(List<MarketLine> row, List<int> copiesRead) {
    final names = [
      for (final reading in {for (final line in row) line.reading})
        ?_nameIn([
          for (final line in row)
            if (line.reading == reading) line,
        ]),
    ];
    return _rowOf(
      numbers: const [],
      names: names,
      copiesRead: copiesRead,
      // They stand there only once, so at least two readings have to agree.
      isSureOfCopies: copiesRead.length > 1,
      shown: [for (final line in row) line.area],
    );
  }

  MarketRow _rowOf({
    required List<String> numbers,
    required List<_Named> names,
    required List<int> copiesRead,
    required bool isSureOfCopies,
    required List<Area> shown,
    int? cents,
    Set<MarketDoubt> doubts = const {},
  }) {
    final read = [...numbers, for (final name in names) ?name.id];
    final (id, others, isSure) = _cardOf(read, [
      for (final name in names) plainText(name.name),
    ]);
    final versions = [for (final name in names) ?name.version];
    final (version, isOneVersion) = _vote(versions);
    final (copies, isOneCount) = _vote(copiesRead);
    return MarketRow(
      cardId: id,
      version: version,
      copies: copies ?? 0,
      cents: cents,
      doubts: {
        ...doubts,
        if (!isSure) .card,
        if (version == null
            ? names.any((name) => name.isVersionUnclear)
            : !isOneVersion || versions.length < 2)
          .version,
        if (!isOneCount || !isSureOfCopies) .copies,
      },
      others: others,
      area: shown.isEmpty ? null : _around(shown),
    );
  }

  static Area _around(List<Area> areas) {
    final left = areas.map((area) => area.left).reduce(math.min);
    final top = areas.map((area) => area.top).reduce(math.min);
    return Area(
      left,
      top,
      areas.map((area) => area.right).reduce(math.max) - left,
      areas.map((area) => area.bottom).reduce(math.max) - top,
    );
  }

  /// Of the [numbers] that were read, the card whose name stands there, as in
  /// [texts], what else it may be, and whether it is clear.
  (String?, List<String>, bool) _cardOf(
    List<String> numbers,
    List<String> texts,
  ) {
    final ids = numbers.toSet().toList();
    final off = {for (final id in ids) id: _offOf(texts, _names[id]!)};
    int readings(String id) => numbers.where((other) => other == id).length;
    ids.sort((a, b) {
      final closer = off[a]!.compareTo(off[b]!);
      return closer != 0 ? closer : readings(b) - readings(a);
    });
    if (ids.isEmpty) return (null, const [], false);
    final id = ids.first;
    final hasRival = ids.skip(1).any((other) => off[other]! < off[id]! + 0.15);
    return (
      id,
      ids.sublist(1),
      !hasRival && readings(id) > 1 && off[id]! < 0.45,
    );
  }

  /// How much of [name] has to change to get what was read, at best.
  static double _offOf(List<String> texts, String name) => texts
      .map((text) => _changes(text, name) / math.max(1, name.length))
      .fold(1, math.min);

  /// The name, number, and version in [lines], which are of one reading.
  _Named? _nameIn(List<MarketLine> lines) {
    // From top to bottom, and in a line from left to right.
    final sorted = [...lines]
      ..sort((a, b) {
        final off = _middle(a.area) - _middle(b.area);
        return off.abs() > a.area.height / 2
            ? off.sign.toInt()
            : a.area.left.compareTo(b.area.left);
      });
    final text = sorted
        .map((line) => line.text.replaceFirst(_copies, '').trim())
        .where((text) => text.isNotEmpty)
        .join(' ');
    // A remark of the seller can follow.
    for (final bracket in _bracket.allMatches(text)) {
      final number = plainText(bracket[1]!);
      if (!_numberLike.hasMatch(number)) continue;
      final rest = text.substring(bracket.end);
      final version = _version.firstMatch(rest);
      return (
        name: text.substring(0, bracket.start),
        id: _byNumber[number],
        version: version == null ? null : int.parse(version[1]!),
        isVersionUnclear: version == null && _openBracket.hasMatch(rest),
      );
    }
    return null;
  }

  /// The number of the card in the column with its set, which is there as
  /// "#048 EX02", or as "#EX01-", "054" below it, and the set.
  String? _numberInInfo(List<MarketLine> info) {
    final start = info
        .where((line) => _infoStart.hasMatch(line.text))
        .firstOrNull;
    if (start == null) return null;
    final words = start.text.replaceAll(RegExp('^[#+× ]+'), '').split(' ');
    final first = plainText(words.first);
    if (first.length == 3) {
      final set = words.length < 2 ? '' : plainText(words[1]);
      // What follows the set can stick to it.
      for (var end = set.length; end > 0; end--) {
        if (_byNumber[set.substring(0, end) + first] case final id?) return id;
      }
      return null;
    }
    final below = info
        .where((line) => _threeDigits.hasMatch(line.text))
        .firstOrNull;
    return below == null
        ? null
        : _byNumber[plainText(words.first.split('-').first) + below.text];
  }

  /// How many signs have to change to get from [a] to [b].
  static int _changes(String a, String b) {
    var last = [for (var i = 0; i <= b.length; i++) i];
    for (var i = 1; i <= a.length; i++) {
      final row = [i];
      for (var j = 1; j <= b.length; j++) {
        row.add(
          math.min(
            last[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
            math.min(last[j], row[j - 1]) + 1,
          ),
        );
      }
      last = row;
    }
    return last.last;
  }
}
