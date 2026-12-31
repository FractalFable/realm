import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../look/moment_look.dart';
import 'edge_shapes.dart';

/// Draws a card around the middle of the canvas, as wide as it is told.
typedef CardDrawing = void Function(Canvas canvas, double width);

/// How a card lies on the table for one moment of a [CardMoment].
class const CardPose({
  /// How large it is, as a part of its usual width.
  final double size = 1,

  /// How far it is turned, in radians.
  final double turn = 0,

  /// How tall it is. Less than 1 when it was just hit from above.
  final double press = 1,
  final double alpha = 1,

  /// How far it is above the table, which says where its shadow is.
  final double lift = 0,

  /// How strong the light around it is, and its color.
  final double edge = 0,
  final Color edgeColor = MomentPen.gold,

  /// How far a gleam has gone over it.
  final double gleam = 0,

  /// How much of its color is gone.
  final double gray = 0,
  final double red = 0,
  final double white = 0,

  /// Another color over it, and how strong that is.
  final Color tint = InkColors.white,
  final double tinted = 0,
});

/// Draws the parts of which every moment is made. A card is [cardWidth] wide,
/// whatever its size on the screen is.
class MomentPen(
  final Canvas canvas, {

  /// The boards, seen from the pen.
  required final Rect boards,
}) {
  static const double cardWidth = 92;
  static const double cardHeight = cardWidth * 88 / 63;
  static const gold = Color(0xFFFFF3C4);
  static const _tau = 2 * math.pi;

  /// Something between 0 and 1 that is always the same for [index].
  static double chance(int index) {
    final wild = math.sin(index * 127.1 + 11.7) * 43758.5453;
    return wild - wild.floorToDouble();
  }

  static Paint _fill(Color color, [double alpha = 1]) =>
      Paint()..color = color.withValues(alpha: color.a * alpha.clamp(0, 1));

  static Paint _line(Color color, double width, [double alpha = 1]) =>
      _fill(color, alpha)
        ..style = .stroke
        ..strokeWidth = width
        ..strokeJoin = .round
        ..strokeCap = .round;

  /// Draws something [at] a place, turned and scaled.
  void placed(
    Offset at,
    VoidCallback draw, {
    double turn = 0,
    double scale = 1,
    double? press,
  }) {
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(turn)
      ..scale(scale, scale * (press ?? 1));
    draw();
    canvas.restore();
  }

  static RRect _cardShape(double width, [double grow = 0]) =>
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: .zero,
          width: width + grow * 2,
          height: width * cardHeight / cardWidth + grow * 2,
        ),
        Radius.circular(width * 0.05 + grow),
      );

  /// A card with its middle [at] a place. Its usual width is [width].
  void card(
    CardDrawing drawing,
    Offset at, {
    double width = cardWidth,
    CardPose pose = const CardPose(),
  }) {
    final alpha = pose.alpha.clamp(0.0, 1.0);
    if (alpha <= 0 || pose.size <= 0.01) return;
    final wide = width * pose.size;
    final shape = _cardShape(wide);
    placed(at, turn: pose.turn, press: pose.press, () {
      if (pose.lift > 0.5) {
        canvas.drawRRect(
          shape.shift(Offset(pose.lift * 0.35, pose.lift)),
          _fill(InkColors.ink, 0.45 * alpha),
        );
      }
      if (pose.edge > 0) {
        for (final (grow, light) in const [(6.0, 0.3), (2.5, 1.0)]) {
          canvas.drawRRect(
            _cardShape(wide, grow),
            _fill(pose.edgeColor, light * pose.edge * alpha),
          );
        }
      }
      final isClear = alpha < 1;
      final tints = [
        if (pose.red > 0) (InkColors.red, pose.red),
        if (pose.white > 0) (InkColors.white, pose.white),
        if (pose.tinted > 0) (pose.tint, pose.tinted),
      ];
      // What lies on the card must not change what is below it.
      if (isClear || pose.gray > 0) {
        canvas.saveLayer(
          shape.outerRect.inflate(wide * 0.1),
          _fill(InkColors.white, alpha),
        );
      }
      drawing(canvas, wide);
      if (pose.gray > 0) {
        canvas.drawRRect(
          shape,
          _fill(const Color(0xFF808080), pose.gray)..blendMode = .saturation,
        );
      }
      for (final (color, strength) in tints) {
        canvas.drawRRect(shape, _fill(color, strength));
      }
      if (pose.gleam > 0 && pose.gleam < 1) _gleam(shape, pose.gleam);
      if (isClear || pose.gray > 0) canvas.restore();
    });
  }

  void _gleam(RRect card, double part) {
    final (w, h) = (card.width, card.height / 2);
    final x = (part * 2.4 - 1.2) * w;
    canvas
      ..save()
      ..clipRRect(card);
    for (final (from, to) in const [(-0.2, 0.12), (0.2, 0.26)]) {
      canvas.drawPath(
        Path()..addPolygon([
          Offset(x + w * from, h),
          Offset(x + w * to, h),
          Offset(x + w * (to + 0.5), -h),
          Offset(x + w * (from + 0.5), -h),
        ], true),
        _fill(InkColors.white, 0.6),
      );
    }
    canvas.restore();
  }

  /// A card that was cut in two, whose parts are [far] from each other.
  void halves(
    CardDrawing drawing,
    Offset at,
    double far, {
    CardPose pose = const CardPose(),
    double width = cardWidth,
  }) {
    final (w, h) = (width * 1.2, width * 0.42);
    for (final side in const [-1.0, 1.0]) {
      canvas.save();
      placed(
        at + Offset(side * far * 0.9, side * far * 0.55),
        turn: side * far * 0.006,
        () {
          canvas.clipPath(
            Path()..addPolygon([
              Offset(-w, h),
              Offset(w, -h),
              Offset(w, side * 2 * w),
              Offset(-w, side * 2 * w),
            ], true),
          );
          card(drawing, .zero, width: width, pose: pose);
        },
      );
      canvas.restore();
    }
  }

  /// A bang with spikes.
  void burst(Offset at, double reach, double scale, Color color) {
    if (scale <= 0) return;
    placed(
      at,
      scale: scale,
      () => InkBurst(reach: reach, color: color).paint(canvas, .zero),
    );
  }

  /// Large letters with a line of ink around them. They fit on the boards.
  void letters(
    String words,
    Offset at,
    double size,
    double scale, {
    Color color = InkColors.white,
    double turn = -0.07,
  }) {
    if (scale <= 0) return;
    final paints = [_line(InkColors.ink, size * 0.2), _fill(color)];
    final texts = [
      for (final paint in paints)
        TextPainter(
          text: TextSpan(
            text: words,
            style: TextStyle(
              fontFamily: RealmTexts.shout,
              fontSize: size,
              height: 1,
              leadingDistribution: .even,
              foreground: paint,
            ),
          ),
          textDirection: .ltr,
        )..layout(),
    ];
    final wide = texts.first.width + size * 0.3;
    final fit = math.min(1, boards.width * 0.94 / wide);
    final half = wide * fit / 2;
    final middle = Offset(
      half * 2 >= boards.width
          ? boards.center.dx
          : at.dx.clamp(boards.left + half, boards.right - half),
      at.dy.clamp(boards.top + size * 0.6, boards.bottom - size * 0.6),
    );
    placed(middle, turn: turn, scale: scale * fit, () {
      for (final text in texts) {
        text
          ..paint(canvas, Offset(-text.width / 2, -text.height / 2))
          ..dispose();
      }
    });
  }

  /// Lines over the boards that all point [at] one place, and leave a circle
  /// [free] around it.
  void speedLines(
    Offset at,
    double free,
    double alpha,
    double time, {
    Color color = InkColors.yellow,
    double sheet = 0.78,
  }) {
    if (alpha <= 0) return;
    final far = boards.width + boards.height;
    final path = Path();
    for (var i = 0; i < 46; i++) {
      final angle = (i + 0.4 * math.sin(i * 5.3)) / 46 * _tau + time * 0.0002;
      final out = Offset.fromDirection(angle);
      final half =
          Offset(-out.dy, out.dx) *
          (far * (0.0115 + 0.0077 * math.sin(i * 3.9)));
      final start =
          free *
          (1.1 + 0.35 * math.sin(i * 2.7) + 0.05 * math.sin(time * 0.03 + i));
      path.addPolygon([
        at + out * start,
        at + out * far + half,
        at + out * far - half,
      ], true);
    }
    canvas
      ..save()
      ..clipRect(boards)
      ..drawRect(boards, _fill(InkColors.ink, sheet * alpha))
      ..drawPath(path, _fill(color, alpha))
      ..restore();
  }

  void ring(
    Offset at,
    double radius,
    double width,
    Color color, [
    double alpha = 1,
  ]) {
    if (alpha <= 0 || radius <= 0 || width <= 0) return;
    canvas.drawCircle(at, radius, _line(color, width, alpha));
  }

  void dot(Offset at, double radius, Color color, [double alpha = 1]) {
    if (alpha <= 0 || radius <= 0) return;
    canvas.drawCircle(at, radius, _fill(color, alpha));
  }

  /// Light with its middle [at] a place.
  void glow(Offset at, double radius, Color color, double alpha) {
    if (alpha <= 0 || radius <= 0) return;
    canvas.drawCircle(
      at,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha.clamp(0, 1)),
            color.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: at, radius: radius)),
    );
  }

  /// A light that flies, with its tail.
  void spark(Offset from, Offset to, double part, Color color) {
    if (part <= 0 || part >= 1) return;
    final head = Offset.lerp(from, to, part)!;
    canvas.drawLine(
      Offset.lerp(from, to, math.max(0, part - 0.35))!,
      head,
      _line(color, 4, 0.9),
    );
    glow(head, 20, color, 0.9);
  }

  /// Dust that a heavy card throws up around it, [part] of the way.
  void dust(Offset at, double part, [double size = 1]) {
    if (part <= 0 || part >= 1) return;
    ring(
      at,
      (45 + 65 * part) * size,
      9 * (1 - part),
      const Color(0xFFE8D3C4),
      1 - part,
    );
    for (var i = 0; i < 16; i++) {
      final out = Offset.fromDirection(
        i / 16 * _tau + chance(i),
        (50 + 45 * part * (0.6 + chance(i + 5))) * size,
      );
      dot(
        at + Offset(out.dx, out.dy * 1.15),
        (3 + 5 * chance(i + 9)) * (1 - part * 0.6) * size,
        const Color(0xFFD9C0AE),
        (1 - part) * 0.8,
      );
    }
  }

  /// Cracks in the table around a card.
  void cracks(Offset at, double alpha) {
    if (alpha <= 0) return;
    final path = Path();
    for (var i = 0; i < 11; i++) {
      var angle = i / 11 * _tau + chance(i) * 0.4;
      var end = at + Offset(math.cos(angle) * 38, math.sin(angle) * 54);
      path.moveTo(end.dx, end.dy);
      for (var j = 0; j < 3; j++) {
        angle += (chance(i * 7 + j) - 0.5) * 1.1;
        end += Offset.fromDirection(angle, 10 + 9 * chance(i + j));
        path.lineTo(end.dx, end.dy);
      }
    }
    canvas.drawPath(path, _line(InkColors.ink, 2.6, alpha));
  }

  /// The shock that runs from one card to another.
  void shock(Offset from, Offset to, double part) {
    if (part <= 0 || part >= 1) return;
    final way = to - from;
    placed(Offset.lerp(from, to, part)!, turn: way.direction, () {
      for (var i = 0; i < 3; i++) {
        canvas.drawArc(
          Rect.fromCircle(center: Offset(-62 - i * 13, 0), radius: 62),
          -math.pi / 4,
          math.pi / 2,
          false,
          _line(InkColors.white, 6 - i * 1.6, 1 - part * 0.4),
        );
      }
    });
  }

  /// One stroke through [at], from its begin to its end.
  void slash(Offset at, double turn, double length, double part) {
    if (part <= 0 || part >= 1) return;
    double end(double begin, double finish) =>
        length * (2 * ((part - begin) / (finish - begin)).clamp(0, 1) - 1);
    final (front, tail) = (end(0, 0.5), end(0.3, 1));
    placed(at, turn: turn, () {
      for (final (color, wide) in const [
        (InkColors.ink, 11.0),
        (InkColors.white, 6.0),
      ]) {
        canvas.drawPath(
          Path()..addPolygon([
            Offset(tail, 0),
            Offset((tail + front) / 2, -wide),
            Offset(front, 0),
            Offset((tail + front) / 2, wide * 0.6),
          ], true),
          _fill(color),
        );
      }
    });
  }

  void shield(Offset at, double scale, double alpha, Color color) {
    if (alpha <= 0) return;
    final path = Path()
      ..moveTo(0, -22)
      ..quadraticBezierTo(10, -15, 19, -15)
      ..quadraticBezierTo(20, 12, 0, 24)
      ..quadraticBezierTo(-20, 12, -19, -15)
      ..quadraticBezierTo(-10, -15, 0, -22);
    placed(at, scale: scale, () {
      canvas
        ..drawPath(path, _fill(InkColors.ink, 0.45 * alpha))
        ..drawPath(path, _line(color, 4, alpha));
    });
  }

  /// A few words on a plate, in front of a card.
  void plate(String words, Offset at, double alpha, Color color) {
    if (alpha <= 0) return;
    final text = TextPainter(
      text: TextSpan(
        text: words,
        style: TextStyle(
          fontFamily: RealmTexts.sans,
          fontSize: 17,
          fontWeight: .w700,
          color: InkColors.white.withValues(alpha: alpha),
        ),
      ),
      textDirection: .ltr,
    )..layout();
    final box = Rect.fromCenter(
      center: at,
      width: text.width + 12,
      height: text.height + 4,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(4)),
      _fill(color, alpha),
    );
    text
      ..paint(canvas, box.topLeft + const Offset(6, 2))
      ..dispose();
  }
}
