import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../look/player_look.dart';
import 'energy_pool_art.dart';

// The drawings are paths of an SVG, which go on in the next line.
// ignore_for_file: missing_whitespace_between_adjacent_strings

const _black = Color(0xFF14090A);
const _white = Color(0xFFFFFFFF);
const _bone = Color(0xFFFFF6E0);

/// What a label on a card is about: a small drawing and a color. The drawings
/// are 24 wide and high.
enum LabelMark(
  final Color color,

  /// The same for a drawing on black.
  final Color light,
  final String path, {

  /// What is on [color] has to be dark.
  final bool isBright = false,

  /// How wide the lines of [path] are, which is filled if this is 0.
  final double line = 0,
}) {
  shield(
    Color(0xFF2F7BFF),
    Color(0xFF8DB8FF),
    'M12 1L22 4.2V12C22 18 17.6 21.5 12 23.5C6.4 21.5 2 18 2 12V4.2z',
  ),
  speed(
    Color(0xFFFF7A1F),
    Color(0xFFFFA65C),
    'M1 3H8L14 12 8 21H1L7 12zM12 3H18L24 12 18 21H12L18 12z',
    isBright: true,
  ),
  slashes(
    Color(0xFFD9201A),
    Color(0xFFFF7A6E),
    'M1 22C6 16 10 9 10 0C16 9 11 18 1 22zM11 23C17 17 20 11 20 2C26 11 21 19 '
    '11 23z',
  ),
  flame(
    Color(0xFF8A3DF0),
    Color(0xFFCFA0FF),
    'M13 0C13 5 21 8 21 15A9 9 0 0 1 3 15C3 11 5 8 7 6C7 9 8 11 10 11'
    'C11 8 9 4 13 0z',
  ),

  /// How a manga draws that somebody is angry.
  anger(
    Color(0xFFD9201A),
    Color(0xFFFF7A6E),
    'M8 0.5V4.5Q8 8 4.5 8H0.5M16 0.5V4.5Q16 8 19.5 8H23.5'
    'M8 23.5V19.5Q8 16 4.5 16H0.5M16 23.5V19.5Q16 16 19.5 16H23.5',
    line: 3.5,
  ),
  brokenShield(
    Color(0xFF14B8C4),
    Color(0xFF7FE6EC),
    'M10.5 1.5L1.5 4.2V12C1.5 17.5 5 21 9 23L11.5 16 7 12.5z'
    'M14.5 1.5L22.5 4.2V12C22.5 17 19.5 20.5 14 23L16.5 14.5 12 11z',
    isBright: true,
  ),

  /// Something that nothing can break.
  gem(
    Color(0xFF14B8C4),
    Color(0xFF7FE6EC),
    'M6 2H18L23.5 9 12 23 0.5 9z',
    isBright: true,
  ),
  stop(
    Color(0xFF6B5F64),
    Color(0xFFCFC2C5),
    'M12 3A9 9 0 1 1 12 21A9 9 0 1 1 12 3zM6 6L18 18',
    line: 4.2,
  ),
  spark(
    Color(0xFFFFD23C),
    Color(0xFFFFD23C),
    'M12 0C13.5 8 16 10.5 24 12C16 13.5 13.5 16 12 24C10.5 16 8 13.5 0 12'
    'C8 10.5 10.5 8 12 0z',
    isBright: true,
  ),

  /// The marks at the end of the word for a loud bang.
  bang(
    Color(0xFFFFD23C),
    Color(0xFFFFD23C),
    'M3 1H10L8.5 15H4.5zM14 1H21L19.5 15H15.5zM4 18H9V23H4zM15 18H20V23H15z',
    isBright: true,
  ),
  bolt(Color(0xFFD9201A), Color(0xFFFF7A6E), 'M15 0L3 14H10L7 24 21 9H13z'),
}

/// A label on a card in one of the drawn designs. [LabelStyle.plain] is not one
/// of them, because it has the colors of the app.
class const CardLabel(
  final String text, {
  required final LabelStyle style,
  required final LabelMark mark,

  /// How large the letters are, before the text scale.
  final double fontSize = 10,

  /// Whether it is not true, although it is printed.
  final bool isLost = false,
  super.key,
}) extends StatelessWidget {
  static const _lost = Color(0xFF6B5F64);

  @override
  Widget build(BuildContext context) {
    final em = MediaQuery.textScalerOf(context).scale(fontSize);
    final color = isLost ? _lost : mark.color;
    final onColor = !isLost && mark.isBright ? _black : _white;
    final (markColor, textColor, padding, gap) = switch (style) {
      .roger => (
        isLost ? const Color(0xFFCFC2C5) : mark.light,
        _bone,
        EdgeInsets.fromLTRB(em * 0.3, em * 0.16, em * 0.66, em * 0.16),
        em * 0.24,
      ),
      .cut => (
        onColor,
        _white,
        EdgeInsets.fromLTRB(em * 0.34, em * 0.15, em * 0.46, em * 0.15),
        em * 0.44,
      ),
      _ => (
        onColor,
        onColor,
        EdgeInsets.fromLTRB(em * 0.46, em * 0.28, em * 0.58, em * 0.28),
        em * 0.22,
      ),
    };
    final label = CustomPaint(
      painter: _LabelPainter(style, color: color, em: em),
      child: Padding(
        padding: padding,
        child: Row(
          mainAxisSize: .min,
          spacing: gap,
          children: [
            CustomPaint(
              size: .square(em * 0.78),
              painter: _MarkPainter(mark, markColor),
            ),
            Flexible(
              child: Text(
                text.toUpperCase(),
                maxLines: 1,
                overflow: .ellipsis,
                textScaler: .noScaling,
                style: TextStyle(
                  inherit: false,
                  fontFamily: RealmTexts.shout,
                  fontSize: em,
                  height: 1,
                  leadingDistribution: .even,
                  textBaseline: .alphabetic,
                  color: textColor,
                  decoration: isLost ? .lineThrough : .none,
                  decorationColor: textColor,
                  decorationThickness: 1.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return style == .sticker
        ? Transform.rotate(angle: -0.025, child: label)
        : label;
  }
}

class const _MarkPainter(final LabelMark mark, final Color color)
    extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final pen = MangaPen(canvas);
    pen.at(
      .zero,
      size.width / 24,
      () => pen.draw(
        mark.path,
        fill: mark.line == 0 ? color : null,
        ink: color,
        line: mark.line,
      ),
    );
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.mark != mark || old.color != color;
}

/// What is below the words.
class const _LabelPainter(
  final LabelStyle style, {
  required final Color color,
  required final double em,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    final paint = Paint();
    switch (style) {
      case .plain:
        break;
      case .sticker:
        // Black, white, black, and the color, one inside the other.
        for (final (inset, ink) in [
          (0.0, _black),
          (0.06, _white),
          (0.17, _black),
          (0.25, color),
        ]) {
          final part = (Offset.zero & size).deflate(inset * em);
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              part,
              topLeft: .circular(part.height * 0.34),
              bottomLeft: .circular(part.height * 0.34),
              topRight: .circular(part.height / 2),
              bottomRight: .circular(part.height / 2),
            ),
            paint..color = ink,
          );
        }
      case .cut:
        final line = math.max<double>(1, em * 0.1);
        // Its ends lean like the letters.
        Path tile(double left, double right, double inset) {
          final lean = height * 0.25;
          double at(double y) => lean * (1 - y / height);
          return Path()..addPolygon([
            Offset(left + at(inset), inset),
            Offset(right - lean + at(inset), inset),
            Offset(right - lean + at(height - inset), height - inset),
            Offset(left + at(height - inset), height - inset),
          ], true);
        }
        canvas
          ..drawPath(tile(0, width, 0), paint..color = _white)
          ..drawPath(
            tile(line * 1.1, width - line * 1.1, line),
            paint..color = _black,
          )
          ..drawPath(tile(line * 1.1, em * 1.48, line), paint..color = color);
      case .roger:
        final edge = Path()
          ..addPolygon([
            Offset.zero,
            Offset(width, 0),
            Offset(width - em * 0.34, height / 2),
            Offset(width, height),
            Offset(0, height),
          ], true);
        final line = math.max<double>(1, em * 0.1);
        canvas
          ..save()
          ..clipPath(edge)
          ..drawRect(Offset.zero & size, paint..color = _black)
          ..drawRect(Rect.fromLTWH(0, 0, width, line), paint..color = color)
          ..drawRect(Rect.fromLTWH(0, height - line, width, line), paint)
          ..restore();
    }
  }

  @override
  bool shouldRepaint(_LabelPainter old) =>
      old.style != style || old.color != color || old.em != em;
}
