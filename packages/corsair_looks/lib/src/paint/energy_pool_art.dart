import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../look/player_look.dart';

// The drawings are paths of an SVG, which go on in the next line.
// ignore_for_file: missing_whitespace_between_adjacent_strings

const _ink = Color(0xFF1B0F0B);

/// How many pieces a pool shows. Where there is more, the number says it.
const _mostPieces = 10;

/// What a pool is drawn on: how large it is, and where each piece of it lies.
/// The first pieces are taken last.
typedef _Sheet = ({Size size, List<Offset> places});

const _sheets = <EnergyGiving, _Sheet>{
  .boom: (
    size: Size(188, 110),
    places: [
      Offset(26, 80),
      Offset(90, 88),
      Offset(145, 84),
      Offset(26, 60),
      Offset(110, 80),
      Offset(160, 60),
      Offset(46, 54),
      Offset(122, 50),
      Offset(70, 20),
      Offset(145, 20),
    ],
  ),
  .chest: (
    size: Size(120, 118),
    places: [
      Offset(32, 70),
      Offset(51, 71),
      Offset(69, 71),
      Offset(88, 70),
      Offset(41, 58),
      Offset(60, 58),
      Offset(79, 58),
      Offset(50, 46),
      Offset(70, 46),
      Offset(60, 35),
    ],
  ),
  .fruit: (
    size: Size(120, 122),
    places: [
      Offset(23, 47),
      Offset(47, 44),
      Offset(73, 44),
      Offset(97, 47),
      Offset(35, 66),
      Offset(60, 65),
      Offset(85, 66),
      Offset(47, 86),
      Offset(73, 86),
      Offset(60, 105),
    ],
  ),
};

/// How high the picture of a pool is best, for its width: where there is room,
/// the one that is not as wide needs more height to look as large.
double energyPoolShapeOf(EnergyGiving look, {required bool hasRoom}) =>
    look == .fruit && hasRoom ? 0.92 : 0.68;

/// The part of [size] that a pool fills, with room for its outline.
Rect _placeIn(Size size, _Sheet sheet) {
  final whole = sheet.size + const Offset(16, 10);
  final fitted = applyBoxFit(.contain, whole, size).destination;
  return Alignment.center.inscribe(fitted, Offset.zero & size);
}

/// Where the piece [index] of a pool lies that is [size] large.
Offset energyPieceIn(EnergyGiving look, Size size, int index) {
  final sheet = _sheets[look]!;
  final place = _placeIn(size, sheet);
  final scale = place.width / (sheet.size.width + 16);
  return place.topLeft +
      (sheet.places[index.clamp(0, _mostPieces - 1)] + const Offset(8, 4)) *
          scale;
}

/// A pool with [count] of [total] Energy in it.
class const EnergyPoolArt({
  required final EnergyGiving look,
  required final int count,
  required final int total,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _PoolPainter(look: look, count: count, total: total),
    size: .infinite,
  );
}

/// Paints what [EnergyPoolArt] shows into [place], in gray if it [isGray].
void paintEnergyPool(
  Canvas canvas,
  Rect place, {
  required EnergyGiving look,
  required int count,
  required int total,
  bool isGray = false,
}) {
  canvas
    ..save()
    ..translate(place.left, place.top);
  if (isGray) {
    canvas.saveLayer(
      (Offset.zero & place.size).inflate(8),
      Paint()..colorFilter = EnergyPieceArt._gray,
    );
  }
  _PoolPainter(
    look: look,
    count: count,
    total: total,
  ).paint(canvas, place.size);
  if (isGray) canvas.restore();
  canvas.restore();
}

/// The colors of [paintBoom], from the top down.
enum BoomColors(final List<Color> fill) {
  fire([Color(0xFFE8261C), Color(0xFFFF8A1F), Color(0xFFFFD23C)]),
  gold([Color(0xFFFFD23C), Color(0xFFFFD23C), Color(0xFFFFD23C)]),
  gray([Color(0xFF8B8583), Color(0xFFB5AFAC), Color(0xFFD8D3D0)]),
  ink([_ink, _ink, _ink]),
}

/// How large the letters of [paintBoom] are at a scale of 1.
const boomSize = Size(175, 111);

/// Paints the word of the first pool around [middle].
void paintBoom(
  Canvas canvas,
  Offset middle,
  double scale, {
  BoomColors colors = .fire,
}) {
  final pen = MangaPen(canvas);
  pen.at(
    middle,
    scale,
    () => pen.at(
      const Offset(-96, -54),
      1,
      () => pen.letters(1, fill: colors.fill),
    ),
  );
}

/// One Energy of a pool.
class const EnergyPieceArt({
  required final EnergyGiving look,

  /// Which one it is, so that no two berries are turned the same way.
  required final int index,

  /// Whether it is used up: without its colors, and turned like a rested card.
  final bool isRested = false,
  super.key,
}) extends StatelessWidget {
  static const _gray = ColorFilter.matrix([
    0.21, 0.72, 0.07, 0, 0, //
    0.21, 0.72, 0.07, 0, 0, //
    0.21, 0.72, 0.07, 0, 0, //
    0, 0, 0, 0.7, 0, //
  ]);

  @override
  Widget build(BuildContext context) {
    final piece = CustomPaint(
      painter: _PiecePainter(look: look, index: index),
      size: .infinite,
    );
    if (!isRested) return piece;
    return ColorFiltered(
      colorFilter: _gray,
      child: RotatedBox(quarterTurns: 1, child: piece),
    );
  }
}

/// What is seen for a moment when Energy lands on a card.
class const EnergyBurstArt({super.key}) extends StatelessWidget {
  static const aspectRatio = 260 / 180;

  @override
  Widget build(BuildContext context) =>
      const CustomPaint(painter: _BurstPainter(), size: .infinite);
}

class _PoolPainter({
  required final EnergyGiving look,
  required final int count,
  required final int total,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sheet = _sheets[look];
    if (sheet == null) return;
    final place = _placeIn(size, sheet);
    canvas
      ..save()
      ..translate(place.left, place.top)
      ..scale(place.width / (sheet.size.width + 16))
      ..translate(8, 4);
    final pen = MangaPen(canvas);
    final places = sheet.places.take(math.max(0, count)).toList().reversed;
    switch (look) {
      case .boom:
        pen.letters(total <= 0 ? 0 : (count / total).clamp(0, 1));
      case .chest:
        pen.chestBack();
        for (final place in places) {
          pen.at(place, 12.5 / 12, pen.coin);
        }
        pen.chestFront();
      case .fruit:
        pen
          ..fruitEdge(places)
          ..stalks();
        for (final (index, place) in places.indexed) {
          final turn = (places.length - 1 - index) * 47.0;
          pen.at(place, 14.5 / 14, () => pen.berry(turn));
        }
        pen.leaves();
      case .button:
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PoolPainter oldDelegate) =>
      look != oldDelegate.look ||
      count != oldDelegate.count ||
      total != oldDelegate.total;
}

class _PiecePainter({
  required final EnergyGiving look,
  required final int index,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final pen = MangaPen(canvas);
    final scale = size.shortestSide / 36;
    pen.at(size.center(.zero), scale, () {
      switch (look) {
        case .boom:
          pen.at(.zero, 15 / 14, pen.spark);
        case .chest:
          pen.at(.zero, 15 / 12, pen.coin);
        case .fruit:
          pen.at(.zero, 15 / 14, () => pen.berry(index * 47));
        case .button:
          break;
      }
    });
  }

  @override
  bool shouldRepaint(_PiecePainter oldDelegate) =>
      look != oldDelegate.look || index != oldDelegate.index;
}

class const _BurstPainter() extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final pen = MangaPen(canvas);
    pen.at(size.center(.zero), size.width / 260, () {
      pen
        ..shape(mangaStar(17, 84, 56, wide: 1.45), fill: _white, line: 5)
        ..shape(
          mangaStar(17, 70, 50, wide: 1.45),
          fill: const Color(0xFFFFD23C),
        )
        ..at(
          const Offset(-96, -54),
          1,
          () => pen.letters(0, empty: const Color(0xFFE8261C)),
        );
    });
  }

  @override
  bool shouldRepaint(_BurstPainter oldDelegate) => false;
}

const _white = Color(0xFFFFFFFF);

/// Draws like a colored panel of a manga: flat colors, one hard shadow, and a
/// thick line of ink around everything.
class MangaPen(final Canvas canvas) {
  static const black = _ink;
  static const white = _white;

  /// Draws what [draw] does around [place], and [scale] times as large.
  void at(Offset place, double scale, VoidCallback draw) {
    canvas
      ..save()
      ..translate(place.dx, place.dy)
      ..scale(scale);
    draw();
    canvas.restore();
  }

  /// [path] in the color [fill], with a line around it that is [line] wide, and
  /// has round corners and ends unless it [isSharp].
  void shape(
    Path path, {
    Color? fill,
    Color ink = _ink,
    double line = 0,
    bool isSharp = false,
  }) {
    if (fill != null) canvas.drawPath(path, Paint()..color = fill);
    if (line == 0) return;
    canvas.drawPath(
      path,
      Paint()
        ..color = ink
        ..style = .stroke
        ..strokeWidth = line
        ..strokeCap = isSharp ? .butt : .round
        ..strokeJoin = isSharp ? .miter : .round,
    );
  }

  /// The same with a path as it is written in an SVG.
  void draw(
    String path, {
    Color? fill,
    Color ink = _ink,
    double line = 0,
    bool isSharp = false,
  }) =>
      shape(_pathOf(path), fill: fill, ink: ink, line: line, isSharp: isSharp);

  void dot(Offset middle, double radius, Color color) =>
      canvas.drawCircle(middle, radius, Paint()..color = color);

  void skull(Color bone, Color holes) {
    draw(
      'M-9.5 0C-10-12 10-12 9.5 0c0 3-1.5 4.5-3.5 5.5V10H-6V5.5'
      'C-8 4.5-9.5 3-9.5 0z',
      fill: bone,
    );
    canvas
      ..drawOval(
        Rect.fromCenter(center: const Offset(-3.6, 0), width: 5.8, height: 6.2),
        Paint()..color = holes,
      )
      ..drawOval(
        Rect.fromCenter(center: const Offset(3.6, 0), width: 5.8, height: 6.2),
        Paint()..color = holes,
      );
    this
      ..draw('M-1.3 5.5L0 3.2 1.3 5.5z', fill: holes)
      ..draw('M-2.2 7.8V9.4M2.2 7.8V9.4', ink: holes, line: 1.3);
  }

  /// A gold coin with a radius of 12.
  void coin() {
    shape(mangaCircle(12), fill: const Color(0xFFFFC93A), line: 2.4);
    draw(
      'M10.7 0A10.7 10.7 0 0 1-9 5.8A12.5 12.5 0 0 0 10.7 0z',
      fill: const Color(0xFFD9801A),
    );
    shape(mangaCircle(8.3), ink: const Color(0xFFA65A10), line: 1.2);
    at(
      const Offset(0, -0.4),
      0.62,
      () => skull(const Color(0xFF7A3C0A), const Color(0xFFFFD766)),
    );
    draw('M-9-3.5A9.7 9.7 0 0 1-3.5-9', ink: const Color(0xFFFFF6CF), line: 2);
  }

  /// A berry with a radius of 14, whose swirl is turned by [degrees].
  void berry(double degrees) {
    shape(mangaCircle(14), fill: const Color(0xFFFF7A2E), line: 2.6);
    draw(
      'M12.6-2A12.7 12.7 0 0 1-9.5 8.4A15 15 0 0 0 12.6-2z',
      fill: const Color(0xFFC93A1C),
    );
    canvas
      ..save()
      ..rotate(degrees * math.pi / 180);
    shape(_swirl, ink: const Color(0xFF7D1A12), line: 2.1);
    canvas.restore();
    draw(
      'M-10-4.5A11 11 0 0 1-4.5-10',
      ink: const Color(0xFFFFF0C2),
      line: 2.6,
    );
  }

  /// A small bang with a radius of about 14.
  void spark() {
    shape(mangaStar(9, 15, 8.8), fill: const Color(0xFFE8261C), line: 2.2);
    shape(mangaStar(9, 10.5, 6.6), fill: const Color(0xFFFFD23C));
    draw('M-5-7.5L-.6-8 -1.6 1.2H-4zM1.4-8L5.8-7.5 4.4 1.2H2z', fill: _ink);
    dot(const Offset(-2.9, 4.6), 1.9, _ink);
    dot(const Offset(3.1, 4.6), 1.9, _ink);
  }

  void chestBack() {
    this
      ..draw(
        'M13 64C8 34 16 12 34 8H86C104 12 112 34 107 64z',
        fill: const Color(0xFF8A4A20),
        line: 4,
      )
      ..draw(
        'M22 64C18 38 25 20 38 17H82C95 20 102 38 98 64z',
        fill: const Color(0xFF3A1A10),
        line: 2.4,
      )
      ..draw('M24 48H96M29 32H91', ink: const Color(0xFF5A2C18), line: 2)
      ..draw('M33 9L41 17M87 9L79 17', line: 2.4);
  }

  void chestFront() {
    const gold = Color(0xFFF2B02C);
    this
      ..draw(
        'M9 72H111L106 112Q105 115 102 115H18Q15 115 14 112z',
        fill: const Color(0xFFB4652A),
        line: 4,
      )
      ..draw(
        'M12 99H108L106 112Q105 113 102 113H18Q15 113 14 112z',
        fill: const Color(0xFF7D3F1A),
      )
      ..draw('M12 86H108M14 100H106', line: 2)
      ..draw(
        'M40 92h12M70 79h10M66 106h14M36 79h6',
        ink: const Color(0xFF5E2C12),
        line: 1.8,
      )
      ..draw('M20 72H33L34 115H23zM87 72H100L97 115H86z', fill: gold, line: 2.4)
      ..draw(
        'M29 74L30 113H33.5L32.5 74zM96 74L93.5 113H96.5L99 74z',
        fill: const Color(0xFFB86A14),
      );
    for (final nail in const [
      Offset(26, 80),
      Offset(27.5, 107),
      Offset(93.5, 80),
      Offset(91.5, 107),
    ]) {
      dot(nail, 1.7, _ink);
    }
    this
      ..draw('M6 66H114V76H6z', fill: const Color(0xFFFFC93A), line: 3)
      ..draw('M8 72H112V75H8z', fill: const Color(0xFFD9801A))
      ..draw('M12 69H48', ink: const Color(0xFFFFF3C4), line: 2)
      ..draw('M45 69H75V88Q75 97 60 101Q45 97 45 88z', fill: gold, line: 3)
      ..at(
        const Offset(60, 83),
        1.08,
        () => skull(const Color(0xFFFFFAF0), _ink),
      );
  }

  static const _curl =
      'M60 40C62 28 56 22 60 13C64 3 78 4 77 13C76 19 68 18 69 13';
  static const _twigs =
      'M23 47L60 32 97 47M35 66L60 40 85 66M47 86L60 44 73 86M60 105V40';
  static const _leftLeaf = 'M59 33C44 36 26 34 12 20C30 10 52 14 59 33z';
  static const _rightLeaf = 'M61 33C76 38 94 38 110 26C94 12 70 14 61 33z';

  /// White around the whole fruit with these [berries], as around the letters,
  /// so that thin twigs are seen on any mat.
  void fruitEdge(Iterable<Offset> berries) {
    for (final (color, wide) in const [(_ink, 3.0), (_white, 0.0)]) {
      this
        ..draw(_curl, ink: color, line: 16 + wide)
        ..draw(_twigs, ink: color, line: 13 + wide)
        ..draw(_leftLeaf, ink: color, line: 10 + wide)
        ..draw(_rightLeaf, ink: color, line: 10 + wide);
      for (final berry in berries) {
        dot(berry, 19.5 + wide / 2, color);
      }
    }
  }

  void stalks() {
    this
      ..draw(_curl, line: 10)
      ..draw(_curl, ink: const Color(0xFF5FA03A), line: 5)
      ..draw(_twigs, line: 6)
      ..draw(_twigs, ink: const Color(0xFF4C7A34), line: 2.6);
  }

  void leaves() {
    const light = Color(0xFF6FBF45);
    const dark = Color(0xFF3F8A34);
    this
      ..draw(_leftLeaf, fill: light, line: 3)
      ..draw('M59 33C44 36 26 34 12 20C30 24 46 26 59 33z', fill: dark)
      ..draw(_rightLeaf, fill: light, line: 3)
      ..draw('M61 33C76 38 94 38 110 26C92 28 76 28 61 33z', fill: dark);
  }

  static const _word =
      'M17 15L36 11 34 95 17 99zM37 39L60 54 52 72 36 61z'
      'M45 14L54 11 61 29 52 33zM61 10L70 7 77 25 68 29z'
      'M80 38L101 50 93 66 75 53z'
      'M74 83C98 79 111 61 114 35L132 38C129 74 109 98 79 102z'
      'M137 12L154 8 149 70 140 71zM158 8L175 5 166 68 157 69z'
      'M138 80L150 78 149 92 137 94zM155 78L167 76 166 90 154 92z';

  /// The word for a loud bang in a manga, filled up to [part] from below.
  void letters(
    double part, {
    Color empty = const Color(0xFF4A3230),
    List<Color>? fill,
  }) {
    final colors = fill ?? BoomColors.fire.fill;
    draw(_word, line: 15);
    draw(_word, ink: _white, line: 7);
    draw(_word, fill: empty);
    if (part > 0) {
      final top = 104 - 100 * part;
      canvas
        ..save()
        ..clipPath(_pathOf(_word))
        ..drawRect(Rect.fromLTRB(0, top, 190, 120), Paint()..color = colors[0]);
      for (final (below, color) in [(8.0, colors[1]), (30.0, colors[2])]) {
        canvas
          ..save()
          ..translate(0, top + below);
        draw(
          'M0 0l14-9 12 7 16-11 14 9 16-10 13 8 17-10 15 9 14-8 13 8 16-9 14 7 '
          '18-6V120H0z',
          fill: color,
        );
        canvas.restore();
      }
      canvas.restore();
    }
    draw(_word, line: 2.6);
  }

  /// The same word in one [color], without an outline.
  void plainLetters(Color color) => draw(_word, fill: color);

  /// The same word in black, with a little white around it.
  void blackLetters() {
    draw(_word, ink: _white, line: 9);
    draw(_word, fill: _ink);
  }
}

/// A circle around the middle.
Path mangaCircle(double radius) =>
    Path()..addOval(Rect.fromCircle(center: .zero, radius: radius));

final Path _swirl = () {
  final path = Path();
  for (var i = 0; i <= 44; i++) {
    final turn = i / 44 * 12.2 + 0.6;
    final far = 1 + i / 44 * 9.2;
    final x = math.cos(turn) * far - 0.8;
    final y = math.sin(turn) * far - 0.6;
    i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
  }
  return path;
}();

/// A star with [points] of about the length [far], and notches at [near]. The
/// more [uneven], the more its points differ.
Path mangaStar(
  int points,
  double far,
  double near, {
  double wide = 1,
  double uneven = 0.16,
}) => Path()
  ..addPolygon([
    for (var i = 0; i < points * 2; i++)
      if ((
            i * math.pi / points - 1.4,
            i.isOdd ? near : far * (1 - uneven + uneven * math.sin(i * 2.7)),
          )
          case (final turn, final length))
        Offset(math.cos(turn) * length * wide, math.sin(turn) * length),
  ], true);

final Map<String, Path> _paths = {};

/// The path that an SVG writes as [text].
Path mangaPath(String text) => _pathOf(text);

/// Reads a path as an SVG writes it, as far as the drawings here need that.
Path _pathOf(String text) => _paths[text] ??= _read(text);

Path _read(String text) {
  final path = Path();
  final parts = RegExp(r'[A-Za-z]|-?(?:\d+\.?\d*|\.\d+)')
      .allMatches(text)
      .map((match) => match[0]!)
      .toList();
  var next = 0;
  var here = Offset.zero;
  double number() => double.parse(parts[next++]);
  var command = '';
  while (next < parts.length) {
    if (double.tryParse(parts[next]) == null) command = parts[next++];
    final from = command == command.toLowerCase() ? here : Offset.zero;
    Offset point() => from + Offset(number(), number());
    switch (command) {
      case 'z':
        path.close();
      case 'M':
        here = point();
        path.moveTo(here.dx, here.dy);
        command = 'L';
      case 'L' || 'l':
        here = point();
        path.lineTo(here.dx, here.dy);
      case 'H' || 'h':
        here = Offset(from.dx + number(), here.dy);
        path.lineTo(here.dx, here.dy);
      case 'V' || 'v':
        here = Offset(here.dx, from.dy + number());
        path.lineTo(here.dx, here.dy);
      case 'Q':
        final bend = point();
        here = point();
        path.quadraticBezierTo(bend.dx, bend.dy, here.dx, here.dy);
      case 'C' || 'c':
        final (first, second) = (point(), point());
        here = point();
        path.cubicTo(
          first.dx,
          first.dy,
          second.dx,
          second.dy,
          here.dx,
          here.dy,
        );
      case 'A':
        final radius = Radius.elliptical(number(), number());
        final turned = number();
        final isLarge = number() == 1;
        final isClockwise = number() == 1;
        here = point();
        path.arcToPoint(
          here,
          radius: radius,
          rotation: turned,
          largeArc: isLarge,
          clockwise: isClockwise,
        );
      default:
        throw FormatException('unknown command "$command"', text);
    }
  }
  return path;
}
