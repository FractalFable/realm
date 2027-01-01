import 'dart:math' as math;
import 'dart:typed_data';

import 'digit_layers.dart';
import 'layers.dart';
import 'raster.dart';

/// Reads how many copies a deck has of each card, from a digit on or beside the
/// card, or from a stack of the same cards.
class CopiesReader(final Raster _picture) {
  late final Sums _light = Sums(
    _picture.light,
    _picture.width,
    _picture.height,
  );

  static final List<Layer> _layers = readLayers(digitLayers, const [
    (3, 3, 1, 12),
    (3, 3, 12, 24),
    (3, 3, 24, 32),
    (6, 6, 32, 32),
    (1, 1, 32, 11),
  ]);

  /// How high a digit may be, for each unit of the width of a card. The network
  /// knows digits that are about [_digitHeight] pixels high.
  static const _digitSizes = [0.085, 0.12, 0.17, 0.24, 0.33];
  static const _digitHeight = 14;

  /// How far beside a card its digit may be, for each unit of its width.
  static const _beside = 0.12;
  static const _above = 0.22;
  static const _below = 0.42;

  /// The number of copies for each of [cards], or `null` where the picture says
  /// nothing. It is sure if all of them make a deck of [deckSize] cards, or if
  /// the digit is very clear. [most] is how many a deck may have of one card.
  /// [printed] has the digits that are printed on each card, which are no number
  /// of copies. Where [areCards] is `false`, there may be something else, which
  /// needs no digit for a whole deck.
  List<({int copies, bool isSure})?> read(
    List<Area> cards, {
    required int most,
    required List<Set<int>> printed,
    List<bool>? areCards,
    int? deckSize,
  }) {
    if (cards.isEmpty) return const [];
    // All digits stand in the same place, so a few cards are enough to find it.
    final few = cards.length <= 4
        ? [for (var i = 0; i < cards.length; i++) i]
        : [for (var i = 0; i < 4; i++) i * (cards.length - 1) ~/ 3];
    final places = <_Place>[
      for (final size in _digitSizes)
        ..._placesOf([for (final i in few) _digitsAt(cards[i], size)], size),
    ]..sort((a, b) => b.score.compareTo(a.score));

    List<(int, double)?>? best;
    _Place? bestPlace;
    var bestScore = 0.0;
    var isWhole = false;
    for (final place in places.take(10)) {
      final read = [for (final card in cards) _digitIn(card, place, most)];
      final there = read.nonNulls.length;
      if (there < cards.length * 0.6) continue;
      var score = there / cards.length + place.score * 0.2;
      // The cost and the like are digits in the same place on each card, too.
      final same = [
        for (final (i, digit) in read.indexed)
          if (digit case (final copies, _)? when printed[i].contains(copies)) i,
      ].length;
      if (same == there && there > 2) score -= 0.8;
      final sum = read.nonNulls.fold(0, (sum, digit) => sum + digit.$1);
      final fits =
          sum == deckSize &&
          read.indexed.every(
            (digit) => digit.$2 != null || !(areCards?[digit.$1] ?? true),
          );
      if (fits) score += 1;
      if (score > bestScore) {
        bestScore = score;
        best = read;
        bestPlace = place;
        isWhole = fits;
      }
    }
    if (best == null || bestPlace == null) {
      return List.filled(cards.length, null);
    }
    return [
      for (final (i, digit) in best.indexed)
        switch (digit) {
          (final copies, final chance) => (
            copies: copies,
            isSure:
                isWhole ||
                chance > 0.95 && _isSteady(cards[i], bestPlace, most, copies),
          ),
          null => null,
        },
    ];
  }

  /// Whether the digit is still [copies] when [card] moves by less than a pixel
  /// or so. The network can be very sure of a wrong one, but not each time.
  bool _isSteady(Area card, _Place place, int most, int copies) {
    final by = card.width * 0.006;
    return const [(-1, -1), (1, -1), (-1, 1), (1, 1)].every((to) {
      final moved = Area(
        card.left + to.$1 * by,
        card.top + to.$2 * by,
        card.width,
        card.height,
      );
      return _digitIn(moved, place, most)?.$1 == copies;
    });
  }

  /// How sure the network is of each digit around [card], in a grid with one
  /// place for every 4 pixels of a card where digits of [size] are as high as
  /// it knows them.
  _Digits _digitsAt(Area card, double size, [_Place? only]) {
    final pixel = card.width * size / _digitHeight;
    final Area(:left, :top, :right, :bottom) = only == null
        ? Area(
            card.left - card.width * _beside,
            card.top - card.width * _above,
            card.width * (1 + 2 * _beside),
            card.height + card.width * (_above + _below),
          )
        : Area(
            card.left + card.width * only.x - pixel * 20,
            card.top + card.width * only.y - pixel * 20,
            pixel * 40,
            pixel * 40,
          );
    final columns = ((right - left) / pixel).round() ~/ 4 * 4;
    final rows = ((bottom - top) / pixel).round() ~/ 4 * 4;
    return _Digits(
      _digitsIn(left, top, rows, columns, pixel),
      x: (left + pixel * 12 - card.left) / card.width,
      y: (top + pixel * 12 - card.top) / card.width,
      step: pixel * 4 / card.width,
    );
  }

  /// What the network says about each fourth of [rows] x [columns] places that
  /// are [pixel] wide, without those near the edge.
  Sheet _digitsIn(
    double left,
    double top,
    int rows,
    int columns,
    double pixel,
  ) {
    var sheet = _contrast(left, top, rows, columns, pixel);
    sheet = largestOf(_layers[0].on(sheet), 2, 2);
    sheet = largestOf(_layers[1].on(sheet), 2, 2);
    sheet = _layers[2].on(sheet);
    sheet = _layers[3].on(sheet, isPadded: false);
    return _layers[4].on(sheet, isLast: true);
  }

  /// The brightness against what is around each pixel, as the network learned
  /// it.
  Sheet _contrast(
    double left,
    double top,
    int rows,
    int columns,
    double pixel,
  ) {
    final light = Uint8List(rows * columns);
    final squares = Float64List(rows * columns);
    for (var y = 0, i = 0; y < rows; y++) {
      for (var x = 0; x < columns; x++, i++) {
        light[i] = _light
            .mean(
              left + x * pixel,
              top + y * pixel,
              left + (x + 1) * pixel,
              top + (y + 1) * pixel,
            )
            .round();
        squares[i] = (light[i] * light[i]).toDouble();
      }
    }
    final means = Sums(light, columns, rows);
    final powers = Sums(squares, columns, rows);
    final sheet = Sheet(rows, columns, 1);
    const reach = 12;
    for (var y = 0, i = 0; y < rows; y++) {
      for (var x = 0; x < columns; x++, i++) {
        final (l, t) = ((x - reach).toDouble(), (y - reach).toDouble());
        final (r, b) = ((x + reach + 1).toDouble(), (y + reach + 1).toDouble());
        final mean = means.mean(l, t, r, b);
        final spread = math.sqrt(
          math.max(0, powers.mean(l, t, r, b) - mean * mean),
        );
        sheet.values[i] = (light[i] - mean) / (spread + 8);
      }
    }
    return sheet;
  }

  /// Where digits are on most of the cards in [digits].
  static List<_Place> _placesOf(List<_Digits> digits, double size) {
    final Sheet(:rows, :columns) = digits.first.sheet;
    final sums = Float64List(rows * columns);
    for (final card in digits) {
      final there = card.chances();
      for (var y = 0; y < math.min(rows, card.sheet.rows); y++) {
        for (var x = 0; x < math.min(columns, card.sheet.columns); x++) {
          // It may be a little beside the place of the other cards.
          var most = 0.0;
          for (var ny = math.max(0, y - 1); ny <= y + 1; ny++) {
            for (var nx = math.max(0, x - 1); nx <= x + 1; nx++) {
              if (ny >= card.sheet.rows || nx >= card.sheet.columns) continue;
              most = math.max(most, there[ny * card.sheet.columns + nx]);
            }
          }
          sums[y * columns + x] += most;
        }
      }
    }
    final _Digits(:x, :y, :step) = digits.first;
    final places = <_Place>[
      for (var i = 0; i < sums.length; i++)
        if (sums[i] > digits.length * 0.45)
          (
            x: x + i % columns * step,
            y: y + i ~/ columns * step,
            size: size,
            score: sums[i] / digits.length,
          ),
    ]..sort((a, b) => b.score.compareTo(a.score));
    final kept = <_Place>[];
    for (final place in places) {
      if (kept.length == 4) break;
      if (kept.every(
        (o) =>
            (o.x - place.x).abs() > step * 1.5 ||
            (o.y - place.y).abs() > step * 1.5,
      )) {
        kept.add(place);
      }
    }
    return kept;
  }

  /// The digit that stands alone in [line], maybe with an "x" or on a sign, and
  /// how likely it is that one. `null` if there is something else.
  (int, double)? digitAlone(Area line) {
    // A part of a table, for example.
    if (line.height > line.width * 2) return null;
    (int, double)? best;
    // The digit is as high as the line, or a sign is.
    for (final part in const [1.0, 0.75, 0.55, 0.4, 0.3]) {
      final pixel = line.height * part / _digitHeight;
      final columns = (line.width / pixel / 4).ceil() * 4 + 32;
      final rows = (line.height / pixel / 4).ceil() * 4 + 32;
      final left = line.left + line.width / 2 - columns * pixel / 2;
      final top = line.top + line.height / 2 - rows * pixel / 2;
      final digits = _digitsIn(left, top, rows, columns, pixel);
      for (var i = 0; i < digits.rows * digits.columns; i++) {
        final (digit, chance) = _Digits.of(digits, i);
        if (digit == null || digit == 0 || chance <= (best?.$2 ?? 0.9)) {
          continue;
        }
        // One that stands beside the line belongs to another one, but the line
        // may be only the "x" in front of it.
        final x = left + (i % digits.columns * 4 + 12) * pixel - line.left;
        final y = top + (i ~/ digits.columns * 4 + 12) * pixel - line.top;
        if (x > 0 && x < line.width + line.height && y > 0 && y < line.height) {
          best = (digit, chance);
        }
      }
    }
    return best;
  }

  /// The number of copies at [place] of [card], and how likely it is that one.
  (int, double)? _digitIn(Area card, _Place place, int most) {
    final digits = _digitsAt(card, place.size, place);
    (int, double)? best;
    for (var i = 0; i < digits.sheet.rows * digits.sheet.columns; i++) {
      final (digit, sure) = digits.at(i);
      if (digit != null &&
          digit > 0 &&
          digit <= most &&
          sure > (best?.$2 ?? 0.4)) {
        best = (digit, sure);
      }
    }
    return best;
  }

  /// How many cards lie in a stack below each of [cards], each a little further
  /// up, down, or to a side, with the same edge to see. At least 1.
  List<int> stacksOf(List<Area> cards, {required int most}) {
    final seen = [
      for (final card in cards)
        for (final (x, y) in const [(0, -1), (0, 1), (-1, 0), (1, 0)])
          if (_stackAt(card, x, y, most: most) case final stack
              when stack.copies > 1)
            stack,
    ]..sort((a, b) => b.likeness.compareTo(a.likeness));
    if (seen.isEmpty) return List.filled(cards.length, 1);
    // All stacks of a picture look the same, so those that are clear tell how
    // far apart the cards are in the others.
    int alike(_Stack stack) => seen.where((o) => o.isLike(stack)).length;
    final usual = seen.reduce((a, b) => alike(b) > alike(a) ? b : a);
    return [
      for (final card in cards)
        _stackAt(card, usual.x, usual.y, most: most, near: usual.by).copies,
    ];
  }

  /// The stack below [card] in one direction. Its cards are about [near] pixels
  /// apart, if that is known.
  _Stack _stackAt(Area card, int x, int y, {required int most, double? near}) {
    final long = y == 0 ? card.width : card.height;
    final (from, to, step) = near == null
        ? (long * 0.035, long * 0.34, math.max(0.5, long * 0.004))
        : (near - 2, near + 2, 0.5);
    final least = near == null ? 0.88 : 0.78;
    var best = _Stack(x, y, from, copies: 1, likeness: least);
    for (var by = from; by <= to; by += step) {
      final edge = Area(
        x > 0 ? card.right - by : card.left,
        y > 0 ? card.bottom - by : card.top,
        x == 0 ? card.width : by,
        y == 0 ? card.height : by,
      );
      var copies = 1;
      var likeness = 1.0;
      while (copies < most) {
        final next = Area(
          edge.left + x * by * copies,
          edge.top + y * by * copies,
          edge.width,
          edge.height,
        );
        final alike = _likeness(edge, next, isUpright: x != 0);
        if (alike < least) break;
        likeness = math.min(likeness, alike);
        copies++;
      }
      final isBetter = near == null || copies == best.copies
          ? likeness > best.likeness
          : copies > best.copies;
      if (copies > 1 && isBetter) {
        best = _Stack(x, y, by, copies: copies, likeness: likeness);
      }
    }
    return best;
  }

  /// How alike two parts of the picture of the same size are, up to 1.
  double _likeness(Area a, Area b, {required bool isUpright}) {
    if (b.left < -1 ||
        b.top < -1 ||
        b.right > _picture.width + 1 ||
        b.bottom > _picture.height + 1) {
      return 0;
    }
    final columns = isUpright ? 4 : 28;
    final rows = isUpright ? 36 : 4;
    var sumA = 0.0;
    var sumB = 0.0;
    var squaresA = 0.0;
    var squaresB = 0.0;
    var both = 0.0;
    // Corners are round, and another card begins at the edges.
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < columns; x++) {
        double at(Area area) => _light.mean(
          area.left + area.width * (0.05 + 0.9 * x / columns),
          area.top + area.height * (0.05 + 0.9 * y / rows),
          area.left + area.width * (0.05 + 0.9 * (x + 1) / columns),
          area.top + area.height * (0.05 + 0.9 * (y + 1) / rows),
        );
        final valueA = at(a);
        final valueB = at(b);
        sumA += valueA;
        sumB += valueB;
        squaresA += valueA * valueA;
        squaresB += valueB * valueB;
        both += valueA * valueB;
      }
    }
    final count = rows * columns;
    final spreadA = squaresA / count - math.pow(sumA / count, 2);
    final spreadB = squaresB / count - math.pow(sumB / count, 2);
    // Without anything to see, it says nothing.
    if (spreadA < 60 || spreadB < 60) return 0;
    return (both / count - sumA * sumB / count / count) /
        math.sqrt(spreadA * spreadB);
  }
}

/// The same cards on top of each other, each [by] pixels beside the next one.
class const _Stack(
  final int x,
  final int y,
  final double by, {
  required final int copies,
  required final double likeness,
}) {
  bool isLike(_Stack other) =>
      x == other.x && y == other.y && (by - other.by).abs() < 2.5;
}

/// Where a digit is, from the corner of a card, and how high, for each unit of
/// the width of the card.
typedef _Place = ({double x, double y, double size, double score});

/// What the network says about each place around a card.
class _Digits(
  final Sheet sheet, {
  required final double x,
  required final double y,
  required final double step,
}) {
  /// The likeliest digit at place [i], or `null` for none, and its chance.
  (int?, double) at(int i) => of(sheet, i);

  /// The same for a [sheet] of its own.
  static (int?, double) of(Sheet sheet, int i) {
    final from = i * sheet.depth;
    var best = 0;
    for (var c = 1; c < sheet.depth; c++) {
      if (sheet.values[from + c] > sheet.values[from + best]) best = c;
    }
    if (best == 0) return (null, 0);
    var all = 0.0;
    for (var c = 0; c < sheet.depth; c++) {
      all += math.exp(sheet.values[from + c] - sheet.values[from + best]);
    }
    return (best - 1, 1 / all);
  }

  /// How likely there is any digit from 1 on at each place.
  Float64List chances() {
    final chances = Float64List(sheet.rows * sheet.columns);
    for (var i = 0; i < chances.length; i++) {
      final (digit, chance) = at(i);
      if (digit != null && digit > 0) chances[i] = chance;
    }
    return chances;
  }
}
