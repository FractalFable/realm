import 'dart:math' as math;
import 'dart:typed_data';

import 'package:corsair_vision/corsair_vision.dart';

/// A picture that tests draw on.
class Drawing(final int width, final int height, {int color = 0xF4F4F0}) {
  final Uint32List _colors = Uint32List(width * height)
    ..fillRange(0, width * height, color);

  void fill(int left, int top, int width, int height, int color) {
    for (
      var y = math.max(0, top);
      y < math.min(this.height, top + height);
      y++
    ) {
      for (
        var x = math.max(0, left);
        x < math.min(this.width, left + width);
        x++
      ) {
        _colors[y * this.width + x] = color;
      }
    }
  }

  void put(Drawing other, int left, int top) {
    for (var y = 0; y < other.height; y++) {
      for (var x = 0; x < other.width; x++) {
        fill(left + x, top + y, 1, 1, other._colors[y * other.width + x]);
      }
    }
  }

  /// Writes [text] with round pens, [height] pixels high. Knows only a few signs.
  void write(
    String text,
    int left,
    int top,
    int height, {
    int color = 0x101010,
  }) {
    final unit = height / 6;
    final pen = height * 0.075;
    for (final (i, sign) in text.split('').indexed) {
      for (final line in _strokes[sign]!.split(' ')) {
        final points = [
          for (var at = 0; at + 1 < line.length; at += 2)
            (
              left + (i * 5.2 + int.parse(line[at])) * unit,
              top + int.parse(line[at + 1]) * unit,
            ),
        ];
        for (var at = 0; at + 1 < points.length; at++) {
          _draw(points[at], points[at + 1], pen, color);
        }
      }
    }
  }

  static const _strokes = {
    ' ': '',
    '(': '3021152536',
    ')': '1021252516',
    '-': '0333',
    '0': '103041453616050110',
    '1': '022026 0646',
    '2': '01103041420646',
    '3': '01103041423313 334445361605',
    '4': '36300444',
    'E': '40000646 0333',
    'S': '4130100102134345361605',
    'T': '0040 2026',
    'X': '0046 4006',
  };

  void _draw((double, double) a, (double, double) b, double pen, int color) {
    final (ax, ay) = a;
    final (bx, by) = b;
    final (dx, dy) = (bx - ax, by - ay);
    final length = math.max(dx * dx + dy * dy, 0.001);
    for (
      var y = (math.min(ay, by) - pen - 1).floor();
      y <= math.max(ay, by) + pen + 1;
      y++
    ) {
      for (
        var x = (math.min(ax, bx) - pen - 1).floor();
        x <= math.max(ax, bx) + pen + 1;
        x++
      ) {
        final along = (((x - ax) * dx + (y - ay) * dy) / length).clamp(0, 1);
        final away = math.sqrt(
          math.pow(x - ax - along * dx, 2) + math.pow(y - ay - along * dy, 2),
        );
        final cover = (pen + 0.5 - away).clamp(0.0, 1.0);
        if (cover > 0) _blend(x, y, color, cover);
      }
    }
  }

  void _blend(int x, int y, int color, double cover) {
    final before = _colors[y * width + x];
    var mixed = 0;
    for (final shift in const [16, 8, 0]) {
      final old = before >> shift & 255;
      final now = color >> shift & 255;
      mixed |= (old + (now - old) * cover).round() << shift;
    }
    _colors[y * width + x] = mixed;
  }

  /// The same, but [scale] times as large.
  Drawing times(int scale) {
    final large = Drawing(width * scale, height * scale);
    for (final (i, color) in _colors.indexed) {
      large.fill(i % width * scale, i ~/ width * scale, scale, scale, color);
    }
    return large;
  }

  Raster get raster {
    final rgba = Uint8List(width * height * 4);
    for (final (i, color) in _colors.indexed) {
      rgba[i * 4] = color >> 16;
      rgba[i * 4 + 1] = color >> 8;
      rgba[i * 4 + 2] = color;
      rgba[i * 4 + 3] = 255;
    }
    return Raster.fromRgba(width, height, rgba);
  }
}

/// Something like a QR code with 25 x 25 units of [unit] pixels, and white
/// around it.
Drawing codePicture(int unit) {
  final random = math.Random(1);
  final code = Drawing(31 * unit, 31 * unit, color: 0xFFFFFF);
  void put(int x, int y, int size, int color) => code.fill(
    (x + 3) * unit,
    (y + 3) * unit,
    size * unit,
    size * unit,
    color,
  );
  for (var i = 0; i < 625; i++) {
    if (random.nextBool()) put(i % 25, i ~/ 25, 1, 0);
  }
  for (final (x, y) in const [(0, 0), (18, 0), (0, 18)]) {
    put(x - (x > 0 ? 1 : 0), y - (y > 0 ? 1 : 0), 8, 0xFFFFFF);
    put(x, y, 7, 0);
    put(x + 1, y + 1, 5, 0xFFFFFF);
    put(x + 2, y + 2, 3, 0);
  }
  return code;
}

/// A made-up card that looks like no other [number].
Drawing cardPicture(int number) {
  final random = math.Random(number);
  int color() => random.nextInt(0x1000000);
  final card = Drawing(100, 140, color: 0x202020)..fill(4, 4, 92, 132, color());
  for (var i = 0; i < 14; i++) {
    card.fill(
      4 + random.nextInt(70),
      4 + random.nextInt(90),
      10 + random.nextInt(18),
      10 + random.nextInt(30),
      color(),
    );
  }
  return card;
}

/// The prints of the made-up cards from 0 to [count].
CardPrints printsOf(int count) => CardPrints([
  for (var i = 0; i < count; i++)
    ('TST-$i', Printer(cardPicture(i).raster).of(const Area(0, 0, 100, 140))),
]);

/// What the reader knows about these cards. The first one is a Leader.
List<ReadableCard> cardsOf(int count) => [
  for (var i = 0; i < count; i++)
    ReadableCard(id: 'TST-$i', name: 'Test $i', isLeader: i == 0),
];
