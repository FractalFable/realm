import 'dart:math' as math;
import 'dart:ui';

import '../look/player_look.dart';
import 'energy_pool_art.dart';

// The drawings are paths of an SVG, which go on in the next line.
// ignore_for_file: missing_whitespace_between_adjacent_strings

const _black = Color(0xFF14090A);
const _white = MangaPen.white;
const _bone = Color(0xFFFFF6E0);
const _gold = Color(0xFFF2B02C);
const _yellow = Color(0xFFFFD23C);
const _red = Color(0xFFE8261C);
const _blue = Color(0xFF2F7BFF);
const _green = Color(0xFF1EB257);

/// Whether [style] is drawn by [paintSetSign].
bool isOfSet(SignStyle style) =>
    SignSet.values.any((set) => set != .classic && set.styles.contains(style));

/// Where the number of a sign is, for a sign that is 1 wide and high.
typedef SetNumber = ({
  double width,
  double height,

  /// As in an [Alignment].
  double top,

  /// In radians.
  double turn,
  Color color,
  Color line,
});

/// How [style] shows a number: what a card adds, or its place.
SetNumber numberOfSet(SignStyle style) {
  final isCounter = style.sign == .counter;
  final (turn, color, line) = switch (style) {
    .rogerCounter => (-0.05, _bone, _black),
    .rogerChosen => (0.0, _black, _gold),
    _ => (-0.12, _white, _black),
  };
  return (
    width: switch (style) {
      .rogerCounter => 0.8,
      _ when isCounter => 0.94,
      _ => 0.5,
    },
    height: isCounter ? 0.44 : 0.58,
    top: switch (style) {
      .stickerCounter => 0.42,
      .cutCounter => 0.46,
      .rogerCounter => 0.34,
      _ => 0,
    },
    turn: turn,
    color: color,
    line: line,
  );
}

const _shield =
    'M0-48C14-39 28-36 42-36C45 2 31 32 0 49C-31 32-45 2-42-36'
    'C-28-36-14-39 0-48z';
const _bolt = 'M17-46L-25 6H-3L-15 46 27-10H4z';

/// Draws a sign of a [SignSet] around the middle, with a radius of 50. Where it
/// [hasNumber], there is room for that.
void paintSetSign(MangaPen pen, SignStyle style, {required bool hasNumber}) =>
    // The drawings are 120 wide, with their outlines.
    pen.at(.zero, 100 / 120, () {
      switch (style) {
        case .cutEnergy:
          _slab(pen, _yellow, _leansRight);
          _turned(pen, -4, 1, () => _letters(pen, 0.54, _yellow));
        case .cutCounter:
          const tile = 'M-58-34L54-50 60 34-48 48z';
          _slab(pen, _red, tile);
          _turned(
            pen,
            14,
            hasNumber ? 0.52 : 0.85,
            () => pen.draw(_bolt, fill: _yellow),
            at: hasNumber ? const Offset(2, -18) : const Offset(1, 0),
          );
        case .cutTarget:
          _slab(pen, _red, _leansRight);
          _turned(pen, 4, 1, () {
            const marks = 'M0-42V-14M0 42V14M-42 0H-14M42 0H14';
            pen
              ..shape(mangaCircle(24), ink: _red, line: 9)
              ..draw(marks, ink: _black, line: 15, isSharp: true)
              ..draw(marks, ink: _white, line: 7.5, isSharp: true)
              ..dot(.zero, 5, _red);
          });
        case .cutBlock:
          _slab(pen, _blue, _leansLeft);
          _turned(
            pen,
            -7,
            0.98,
            () => pen
              ..draw('M-33-34L1-43 37-33 33 10 2 42-28 12z', fill: _white)
              ..draw('M1-43L37-33 33 10 2 42z', fill: _blue)
              ..draw('M-33-10L36-22 35-9-31 4z', fill: _black),
          );
        case .cutChosen:
          _slab(pen, _green, _leansLeft);
          if (!hasNumber) {
            pen.draw('M-38 2L-24-12-8 10 34-38 44-26-6 36z', fill: _white);
          }
        case .stickerEnergy:
          final burst = mangaStar(15, 62, 48, uneven: 0.05);
          pen
            ..shape(burst, ink: _black, line: 9)
            ..shape(burst, fill: _yellow)
            ..shape(_burstDots, fill: const Color(0xFFFF8A1F))
            ..at(
              const Offset(-96 * 0.64, -53 * 0.64),
              0.64,
              () => pen.letters(1),
            );
        case .stickerCounter:
          final burst = mangaStar(13, 62, 45);
          pen
            ..shape(burst, ink: _black, line: 12)
            ..shape(burst, fill: _white, ink: _white, line: 6)
            ..shape(mangaStar(13, 58, 42), fill: _red)
            ..shape(mangaStar(13, 47, 33), fill: _yellow);
          _turned(
            pen,
            12,
            hasNumber ? 0.6 : 0.95,
            () => pen
              ..draw(_bolt, ink: _black, line: 16)
              ..draw(_bolt, fill: _white),
            at: hasNumber ? const Offset(3, -23) : .zero,
          );
        case .stickerTarget:
          const marks = 'M0-54V-22M0 54V22M-54 0H-22M54 0H22';
          for (final (color, line) in const [
            (_black, 25.0),
            (_white, 18.0),
            (_red, 10.0),
          ]) {
            pen
              ..shape(mangaCircle(35), ink: color, line: line)
              ..draw(marks, ink: color, line: line * 0.97, isSharp: true);
          }
          pen
            ..dot(.zero, 9, _black)
            ..dot(.zero, 6, _red);
        case .stickerBlock:
          _turned(pen, -8, 1, () {
            _sticker(pen, mangaPath(_shield), const Color(0xFFDCE6F0));
            pen
              ..shape(_shieldDots, fill: const Color(0xFF8FA6BD))
              ..at(
                .zero,
                0.74,
                () => pen
                  ..draw(_shield, fill: _blue, ink: _black, line: 5)
                  ..shape(_shieldDots, fill: const Color(0xFF1447B0))
                  ..draw('M-43-14L0 12 43-14 40 10 0 36-40 10z', fill: _white),
              )
              ..draw('M-36-29C-37-10-34 4-28 15', ink: _white, line: 4);
          });
        case .stickerChosen:
          if (hasNumber) {
            _sticker(pen, mangaStar(9, 50, 38, uneven: 0), _green);
          } else {
            _turned(pen, -5, 1, () {
              _sticker(
                pen,
                mangaPath('M-48 2L-28-16-10 6 32-44 52-26-7 42z'),
                _green,
              );
              pen.draw('M-10 14L34-36', ink: const Color(0xFF8CF0AE), line: 5);
            });
          }
        case .rogerEnergy:
          pen
            ..shape(_torn, fill: _black, ink: _bone, line: 3)
            ..shape(mangaCircle(45), ink: _gold, line: 3.5)
            ..at(
              const Offset(-96 * 0.57, -53 * 0.57),
              0.57,
              () => pen.letters(1, fill: BoomColors.gold.fill),
            );
        case .rogerCounter:
          for (final side in const [1.0, -1.0]) {
            _sword(pen, side);
          }
          if (hasNumber) {
            pen.draw(
              'M-58-4C-36-14-20 4 0-4C20-12 38-14 58-4L52 14 60 34'
              'C38 26 20 42 0 34C-20 26-36 26-58 36L-51 16z',
              fill: _red,
              ink: _black,
              line: 5,
            );
          }
        case .rogerTarget:
          for (final (color, wide) in const [(_black, 21.0), (_bone, 12.0)]) {
            for (final degrees in const [40.0, -40.0]) {
              _turned(pen, degrees, 1.08, () => _bones(pen, color, wide));
            }
          }
          pen
            ..shape(mangaCircle(29), ink: _black, line: 18)
            ..shape(mangaCircle(29), ink: _red, line: 9.5)
            ..dot(.zero, 10, _black)
            ..dot(.zero, 7.5, _red);
        case .rogerBlock:
          pen.at(.zero, 1.08, () {
            pen
              ..draw(_shield, ink: _black, line: 15)
              ..draw(_shield, ink: _gold, line: 8)
              ..draw(_shield, fill: _black)
              ..at(const Offset(0, -4), 3.1, () => pen.skull(_bone, _black));
          });
        case .rogerChosen:
          pen
            ..shape(_torn, fill: _gold, ink: _black, line: 5)
            ..shape(mangaCircle(43), ink: const Color(0xFF9C5A10), line: 3.5);
          if (!hasNumber) {
            for (final (color, line) in const [(_black, 17.0), (_bone, 8.0)]) {
              pen.draw('M-28 0L-8 20 28-22', ink: color, line: line);
            }
          }
        case _:
          throw ArgumentError.value(style, 'style', 'is in no set');
      }
    });

const _leansLeft = 'M-46-40L34-52 50 32-38 50z';
const _leansRight = 'M-38-50L50-38 40 46-50 36z';

/// A black tile with a white edge, and a second one in [color] below it.
void _slab(MangaPen pen, Color color, String tile) => pen
  ..at(
    const Offset(5, 6),
    1,
    () => pen.draw(tile, fill: color, ink: color, line: 4, isSharp: true),
  )
  ..draw(tile, fill: _black, ink: _white, line: 4.5, isSharp: true);

/// A [shape] that is cut out of white paper.
void _sticker(MangaPen pen, Path shape, Color fill) => pen
  ..shape(shape, ink: _black, line: 19)
  ..shape(shape, ink: _white, line: 12)
  ..shape(shape, fill: fill, ink: _black, line: 5);

void _letters(MangaPen pen, double scale, Color color) => pen.at(
  Offset(-96 * scale, -53 * scale),
  scale,
  () => pen.plainLetters(color),
);

void _turned(
  MangaPen pen,
  double degrees,
  double scale,
  VoidCallback draw, {
  Offset at = .zero,
}) => pen.at(at, scale, () {
  pen.canvas
    ..save()
    ..rotate(degrees * math.pi / 180);
  draw();
  pen.canvas.restore();
});

void _bones(MangaPen pen, Color color, double wide) {
  pen.draw('M-42 0H42', ink: color, line: wide);
  for (final x in const [-45.0, 45.0]) {
    for (final y in const [-7.0, 7.0]) {
      pen.dot(Offset(x, y), wide * 0.38 + 5, color);
    }
  }
}

/// One of two swords that cross. [side] is 1 or -1.
void _sword(MangaPen pen, double side) {
  pen.canvas
    ..save()
    ..scale(side, 1);
  _turned(
    pen,
    -45,
    1,
    () => pen
      ..draw('M0 46V-34', ink: _black, line: 20)
      ..draw(
        'M-6 24C-9-4-6-30 9-54C11-26 9 0 6 24z',
        fill: _bone,
        ink: _black,
        line: 3,
      )
      ..draw('M-15 25H15', ink: _gold, line: 8)
      ..draw('M0 31V43', ink: const Color(0xFFB4652A), line: 9),
  );
  pen.canvas.restore();
}

final Path _torn = mangaStar(22, 58, 52, uneven: 0.1);
final Path _burstDots = _dots(mangaStar(15, 58, 44, uneven: 0.05));
final Path _shieldDots = _dots(mangaPath(_shield));

/// The dots of a printed shadow at the lower right of [shape].
Path _dots(Path shape) {
  final dots = Path();
  for (var row = 0; row < 14; row++) {
    for (var x = row.isOdd ? -44.0 : -48.0; x <= 56; x += 8) {
      final middle = Offset(x, row * 8.0 - 48);
      final dark = (middle.dx + middle.dy + 20) / 42;
      if (dark < 0.35 || !shape.contains(middle)) continue;
      dots.addOval(
        Rect.fromCircle(center: middle, radius: math.min(3.4, dark * 1.9)),
      );
    }
  }
  return dots;
}
