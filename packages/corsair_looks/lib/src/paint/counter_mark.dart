import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Says at the left edge of a card what it adds as a Counter, on the red that
/// players know from there. It is larger than what is printed, and covers that.
/// The card itself says the same to screen readers.
class const CounterMark({
  /// What the game calls a Counter.
  required final String word,

  /// What it adds, or 0 for a card that only has an effect.
  required final int counter,

  /// How wide the card is.
  required final double width,
  super.key,
}) extends StatelessWidget {
  /// The red of the mark, and the brighter one of a card that a tap uses up.
  static const red = Color(0xFFD3202A);
  static const bright = Color(0xFFFF1F1F);

  static const _white = Color(0xFFFFFFFF);

  /// How much of a card that is [width] wide it covers from the left.
  static double widthOn(double width) => math.max(15, width * 0.142);

  /// On a small card, the word could not be read.
  bool get _hasWord => width >= (counter > 0 ? 150 : 60);

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style
        .copyWith(color: _white, fontWeight: .w800, height: 1);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: CustomPaint(
          painter: const _MarkPainter(),
          child: Padding(
            // Its ends are slanted.
            padding: EdgeInsets.symmetric(vertical: widthOn(width) * 0.34),
            child: RotatedBox(
              quarterTurns: 3,
              child: FittedBox(
                child: Padding(
                  padding: const .symmetric(horizontal: 2, vertical: 5),
                  child: Row(
                    children: [
                      const CustomPaint(
                        painter: CounterBolt(),
                        size: Size(17, 22),
                      ),
                      const SizedBox(width: 6),
                      if (_hasWord)
                        Text(
                          word.toUpperCase(),
                          textScaler: .noScaling,
                          style: style.copyWith(fontSize: 17),
                        ),
                      if (_hasWord && counter > 0) const SizedBox(width: 5),
                      if (counter > 0)
                        Text(
                          '+$counter',
                          textScaler: .noScaling,
                          style: style.copyWith(fontSize: 24),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The red below the words. Its right side is shorter, as if it was cut.
class const _MarkPainter() extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    final cut = width * 0.42;
    final path = Path()
      ..addPolygon([
        Offset.zero,
        Offset(width - cut * 0.55, cut * 0.6),
        Offset(width, cut * 1.25),
        Offset(width, height - cut * 1.25),
        Offset(width - cut * 0.55, height - cut * 0.6),
        Offset(0, height),
      ], true);
    final line = Paint()
      ..style = .stroke
      ..strokeJoin = .round;
    canvas
      ..drawPath(
        path,
        line
          ..strokeWidth = math.max(2.5, width * 0.13)
          ..color = const Color(0xFF14090A),
      )
      ..drawPath(
        path,
        line
          ..strokeWidth = math.max(1, width * 0.055)
          ..color = const Color(0xFFFFB8A6),
      )
      ..drawPath(path, Paint()..color = CounterMark.red);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => false;
}

/// A yellow bolt of lightning with the head of an arrow, that points up to the
/// right.
class const CounterBolt() extends CustomPainter {
  static const _corners = [
    Offset(1, 0),
    Offset(0.97, 0.36),
    Offset(0.79, 0.31),
    Offset(0.64, 0.45),
    Offset(0.96, 0.47),
    Offset(0, 1),
    Offset(0.47, 0.64),
    Offset(0.19, 0.61),
    Offset(0.55, 0.30),
    Offset(0.27, 0.28),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addPolygon([
        for (final corner in _corners)
          Offset(corner.dx * size.width, corner.dy * size.height),
      ], true);
    canvas
      ..drawPath(
        path,
        Paint()
          ..style = .stroke
          ..strokeWidth = size.height * 0.11
          ..color = const Color(0xFF14090A),
      )
      ..drawPath(
        path,
        Paint()
          ..shader = const LinearGradient(
            begin: .topRight,
            end: .bottomLeft,
            colors: [Color(0xFFFFF07A), Color(0xFFFFC21E)],
          ).createShader(Offset.zero & size),
      );
  }

  @override
  bool shouldRepaint(CounterBolt old) => false;
}
