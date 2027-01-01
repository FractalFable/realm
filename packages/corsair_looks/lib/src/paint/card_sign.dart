import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../look/player_look.dart';
import 'counter_mark.dart';
import 'energy_pool_art.dart';
import 'sign_sets.dart';

// The drawings are paths of an SVG, which go on in the next line.
// ignore_for_file: missing_whitespace_between_adjacent_strings

/// Gives the signs below it the picture that the operator has for Energy. Goes
/// around the whole app, so that the settings can show it, too.
class const EnergyPictureScope({
  /// A card, of which signs show the upper middle, or `null` for none.
  required final ImageProvider? picture,
  required super.child,
  super.key,
}) extends InheritedWidget {
  static ImageProvider? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EnergyPictureScope>()?.picture;

  @override
  bool updateShouldNotify(EnergyPictureScope old) => picture != old.picture;
}

/// A round sign on a card, [size] wide and high. It says nothing to screen
/// readers, because the card does. [SignStyle.edge] is a [CounterMark] instead.
class const SignArt({
  required final SignStyle style,
  required final double size,

  /// Which place a chosen card has, instead of the drawing.
  final int? place,

  /// What a card adds as a Counter, or 0 for one that only has an effect.
  final int counter = 0,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SizedBox.square(
      dimension: size,
      child: switch (style) {
        .bolt => _flat(context, RealmIcons.lightning),
        .crosshair => _flat(context, RealmIcons.crosshair),
        .shield => _flat(context, RealmIcons.shield),
        .check => _flat(
          context,
          RealmIcons.check,
          color: colors.brand,
          onColor: colors.onBrand,
        ),
        .picture => switch (EnergyPictureScope.maybeOf(context)) {
          final picture? => _picture(picture),
          null => _drawn(.print),
        },
        .burst || .seal || .edge => _counter(),
        _ when isOfSet(style) => _ofSet(),
        _ => _drawn(style),
      },
    );
  }

  /// An icon on one color of the app.
  Widget _flat(
    BuildContext context,
    IconData icon, {
    Color? color,
    Color? onColor,
  }) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: .circle,
        color: color ?? colors.ember,
        border: Border.all(color: colors.surface, width: 2),
      ),
      child: place == null
          ? Icon(icon, size: size * 0.6, color: onColor ?? colors.ground)
          : FittedBox(
              child: Padding(
                padding: const .symmetric(horizontal: 8),
                child: Text(
                  '$place',
                  style: context.texts.label.copyWith(color: onColor),
                ),
              ),
            ),
    );
  }

  Widget _drawn(SignStyle style) => CustomPaint(
    painter: SignPainter(style, isBlank: place != null),
    child: place == null
        ? null
        : Center(
            child: _Number('$place', width: size * 0.5, height: size * 0.5),
          ),
  );

  /// One of a [SignSet], with its number on it.
  Widget _ofSet() {
    final text = place != null
        ? '$place'
        : counter > 0
        ? '+$counter'
        : null;
    final number = text == null ? null : numberOfSet(style);
    return CustomPaint(
      painter: SignPainter(style, isBlank: text != null),
      child: number == null
          ? null
          : Align(
              alignment: Alignment(0, number.top),
              child: Transform.rotate(
                angle: number.turn,
                child: _Number(
                  text!,
                  width: size * number.width,
                  height: size * number.height,
                  family: RealmTexts.shout,
                  color: number.color,
                  line: number.line,
                ),
              ),
            ),
    );
  }

  Widget _picture(ImageProvider picture) => DecoratedBox(
    position: .foreground,
    decoration: BoxDecoration(
      shape: .circle,
      border: Border.all(color: MangaPen.black, width: size * 0.05),
    ),
    child: ClipOval(
      child: Transform.scale(
        scale: 1.06, // Without the frame of the card.
        child: Image(
          image: picture,
          fit: .cover,
          // Where the art of a card is, above its text.
          alignment: const Alignment(0, -0.47),

          excludeFromSemantics: true,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _drawn(.print),
          frameBuilder: (_, child, frame, isThere) =>
              isThere || frame != null ? child : _drawn(.print),
        ),
      ),
    ),
  );

  Widget _counter() {
    final hasNumber = counter > 0;
    return CustomPaint(
      painter: SignPainter(style),
      child: Column(
        mainAxisAlignment: .center,
        children: [
          CustomPaint(
            painter: const CounterBolt(),
            size: const Size(17, 22) * (size * (hasNumber ? 0.013 : 0.025)),
          ),
          if (hasNumber)
            _Number('+$counter', width: size * 0.8, height: size * 0.36),
        ],
      ),
    );
  }
}

/// With a line around it, so that it can be read on any color.
class const _Number(
  final String text, {
  required final double width,
  required final double height,

  /// That of the text around it if `null`.
  final String? family,
  final Color color = MangaPen.white,
  final Color line = MangaPen.black,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.copyWith(
      fontFamily: family,
      fontSize: 40,
      // The letters of a set are bold already.
      fontWeight: family == null ? .w900 : .w400,
      height: 1,
    );
    Widget write(TextStyle style) =>
        Text(text, textScaler: .noScaling, maxLines: 1, style: style);
    return SizedBox(
      width: width,
      height: height,
      child: FittedBox(
        child: Stack(
          children: [
            ExcludeSemantics(
              child: write(
                style.copyWith(
                  foreground: Paint()
                    ..style = .stroke
                    ..strokeWidth = 9
                    ..strokeJoin = .round
                    ..color = line,
                ),
              ),
            ),
            write(style.copyWith(color: color)),
          ],
        ),
      ),
    );
  }
}

/// Draws the signs that are no icon.
@visibleForTesting
class const SignPainter(
  final SignStyle style, {

  /// Leaves room for a number.
  final bool isBlank = false,
}) extends CustomPainter {
  static const _red = Color(0xFFE0202A);
  static const _yellow = Color(0xFFFFD23C);

  @override
  void paint(Canvas canvas, Size size) {
    final pen = MangaPen(canvas);
    // Everything is drawn in a circle with a radius of 50.
    pen.at(size.center(.zero), size.shortestSide / 100, () {
      switch (style) {
        case .letters:
          _letters(pen);
        case .print:
          _print(pen);
        case .coin:
          pen.at(.zero, 3.7, pen.coin);
        case .berry:
          pen.at(.zero, 3.2, () => pen.berry(20));
        case .bullseye:
          _bullseye(pen);
        case .cross:
          _cross(pen);
        case .arrow:
          _arrow(pen);
        case .roundShield:
          _roundShield(pen);
        case .crest:
          _crest(pen);
        case .burst:
          pen
            ..shape(mangaStar(13, 58, 45), fill: MangaPen.white, line: 4)
            ..shape(mangaStar(13, 51, 40), fill: CounterMark.red);
        case .seal || .edge:
          pen
            ..shape(mangaCircle(47), fill: CounterMark.red, line: 5)
            ..shape(mangaCircle(41), ink: const Color(0xFFFFB8A6), line: 2.5);
        case .stamp:
          pen
            ..shape(_ring(16, 49, 43), fill: const Color(0xFF1E9E4A), line: 4)
            ..shape(mangaCircle(36), ink: const Color(0xFFBFF5CB), line: 2.5);
          if (!isBlank) {
            for (final (color, line) in const [
              (MangaPen.black, 19.0),
              (MangaPen.white, 11.0),
            ]) {
              pen.draw('M-20 1L-6 16 21-15', ink: color, line: line);
            }
          }
        case .star:
          final star = _ring(5, 53, 27);
          pen
            ..shape(star, line: 13)
            ..shape(star, ink: MangaPen.white, line: 6)
            ..shape(star, fill: const Color(0xFFFFC22E))
            ..draw(
              'M0-46L0 0 42-14 24 8 31 42 0 26z',
              fill: const Color(0x33B35A00),
            );
        case .picture || .bolt || .crosshair || .shield || .check:
          break; // An icon or a picture.
        case _:
          paintSetSign(pen, style, hasNumber: isBlank);
      }
    });
  }

  /// A regular star with [points].
  static Path _ring(int points, double far, double near) => Path()
    ..addPolygon([
      for (var i = 0; i < points * 2; i++)
        Offset.fromDirection(
          i * math.pi / points - math.pi / 2,
          i.isOdd ? near : far,
        ),
    ], true);

  /// Wedges from the edge of a circle to about [near] of its middle.
  static Path _rays(int count, double near, double wide) {
    final path = Path();
    for (var i = 0; i < count; i++) {
      final turn = i * math.pi * 2 / count;
      final half = math.pi / count * wide * (0.7 + 0.3 * math.sin(i * 4.1));
      path.addPolygon([
        Offset.fromDirection(turn - half, 48),
        Offset.fromDirection(turn, near + 5 * math.sin(i * 2.7)),
        Offset.fromDirection(turn + half, 48),
      ], true);
    }
    return path;
  }

  /// The middle of the letters lies in the middle of the sign.
  static void _word(MangaPen pen, double scale, VoidCallback draw) =>
      pen.at(Offset(-96 * scale, -53 * scale), scale, draw);

  static void _letters(MangaPen pen) {
    pen
      ..shape(mangaCircle(47), fill: const Color(0xFF8E1220), line: 6)
      ..shape(_rays(16, 8, 1), fill: const Color(0xFFC4202B))
      ..shape(mangaCircle(45), ink: _yellow, line: 3);
    _word(pen, 0.56, () => pen.letters(1));
  }

  static void _print(MangaPen pen) {
    pen
      ..shape(mangaCircle(47), fill: const Color(0xFFF6F4EF), line: 6)
      ..shape(_rays(26, 34, 0.7), fill: MangaPen.black);
    _word(pen, 0.5, pen.blackLetters);
  }

  static void _bullseye(MangaPen pen) {
    pen
      ..shape(mangaCircle(47), fill: _red, line: 6)
      ..dot(.zero, 35, MangaPen.white)
      ..dot(.zero, 23, _red)
      ..dot(.zero, 11, MangaPen.white);
  }

  static void _cross(MangaPen pen) {
    const cross =
        'M-44-30L-29-45 1-14 30-44 44-29 15 1 45 31 30 45 0 15-31 44-45 29-14-1z';
    pen
      ..draw(cross, line: 13)
      ..draw(cross, ink: MangaPen.white, line: 6)
      ..draw(cross, fill: _red)
      ..draw('M-38-30L-30-38 0-7 29-37', ink: const Color(0xFFFF8A86), line: 3);
  }

  static void _arrow(MangaPen pen) {
    const arrow = 'M-15-46H15V-4H40L0 46-40-4H-15z';
    pen
      ..draw(arrow, line: 13)
      ..draw(arrow, ink: MangaPen.white, line: 6)
      ..draw(arrow, fill: _yellow)
      ..draw('M2-46H15V-4H40L0 46z', fill: const Color(0xFFFF9A1F));
  }

  static void _roundShield(MangaPen pen) {
    const steel = Color(0xFFC9D3DC);
    pen
      ..shape(mangaCircle(47), fill: steel, line: 5)
      ..shape(mangaCircle(37), fill: const Color(0xFFB4652A), line: 3)
      ..draw(
        'M-20-31V31M0-37V37M20-31V31',
        ink: const Color(0xFF6B3513),
        line: 3,
      )
      ..shape(mangaCircle(14), fill: steel, line: 4)
      ..draw('M-7-3A8 8 0 0 1-2-8', ink: MangaPen.white, line: 3);
    for (var i = 0; i < 8; i++) {
      pen.dot(
        Offset.fromDirection(math.pi / 8 + i * math.pi / 4, 42),
        2.6,
        MangaPen.black,
      );
    }
  }

  static void _crest(MangaPen pen) {
    const shield =
        'M0-46C14-38 27-35 41-35C44 2 30 32 0 47C-30 32-44 2-41-35'
        'C-27-35-14-38 0-46z';
    pen
      ..draw(shield, line: 13)
      ..draw(shield, ink: const Color(0xFFFFC93A), line: 7)
      ..draw(shield, fill: const Color(0xFF2F6FE0))
      ..draw(
        'M0-46C14-38 27-35 41-35C44 2 30 32 0 47z',
        fill: const Color(0xFF1B4AA8),
      )
      ..at(
        const Offset(0, -2),
        0.46,
        () => pen.shape(_ring(5, 53, 24), fill: MangaPen.white),
      );
  }

  @override
  bool shouldRepaint(SignPainter old) =>
      old.style != style || old.isBlank != isBlank;
}
