import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_tile.dart';
import 'waiting_ring.dart';

/// The few colors of a printed manga. They are the same in every theme, because
/// they are seen on top of pictures.
abstract final class InkColors {
  static const ink = Color(0xFF14090A);
  static const white = Color(0xFFFFFFFF);
  static const red = Color(0xFFE8261C);

  /// A red that ink can be read on.
  static const coral = Color(0xFFFF7466);
  static const blue = Color(0xFF2F6FD0);

  /// A blue that is seen on ink.
  static const sky = Color(0xFF6FB2FF);
  static const yellow = Color(0xFFFFD23C);
  static const green = Color(0xFF7FE08A);
}

/// Gives what is on ink the colors that can be read there, whatever the theme
/// of the page is.
class const InkTheme({required final WidgetBuilder builder, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => RealmTheme(
    style: RealmStyle(
      AppBranding(
        name: 'Ink',
        primaryColorArgb: RealmStyle.of(context).brand.toARGB32(),
      ),
      brightness: .dark,
      finish: RealmStyle.of(context).finish,
    ),
    child: Builder(
      // The page gives icons and text a color, too.
      builder: (ink) => IconTheme.merge(
        data: IconThemeData(color: ink.colors.ink),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: ink.colors.ink),
          child: Builder(builder: builder),
        ),
      ),
    ),
  );
}

/// How far each corner is from that of the child, to the right and down: at the
/// top left, the top right, the bottom right, and the bottom left.
typedef _Cut = (Offset, Offset, Offset, Offset);

/// A piece of paper that was cut with a few quick strokes, with another one in
/// the color [accent] sticking out below it. While the match waits for what is
/// on it, that one swells.
class const InkPlate({
  required final Widget child,
  required final Color accent,
  final Color color = InkColors.ink,

  /// From the left to the right, instead of the [color].
  final List<Color>? fills,
  final bool isWaiting = false,
  final EdgeInsets padding = const .symmetric(horizontal: 18, vertical: 4),
  final _Cut _cut = _free,
  final _Cut? _below = _freeBelow,

  /// How far the child is turned, so that it follows the cut.
  final double tilt = 0,
  super.key,
}) extends StatelessWidget {
  /// One that comes in from the left edge of the page.
  const new left({
    required Widget child,
    required Color accent,
    Color color = InkColors.ink,
    Key? key,
  }) : this(
         child: child,
         accent: accent,
         color: color,
         padding: const .fromLTRB(8, 6, 18, 6),
         cut: const (
           Offset(-9, 3),
           Offset(0, -3),
           Offset(-11, -1),
           Offset(-9, 2),
         ),
         below: const (
           Offset(-9, 6),
           Offset(5, -5),
           Offset(-6, 5),
           Offset(-9, 9),
         ),
         tilt: -0.035,
         key: key,
       );

  /// One that comes in from the right edge of the page.
  const new right({
    required Widget child,
    required Color accent,
    Color color = InkColors.ink,
    Key? key,
  }) : this(
         child: child,
         accent: accent,
         color: color,
         padding: const .fromLTRB(16, 5, 6, 6),
         cut: const (Offset(6, 2), Offset(9, -3), Offset(9, 1), Offset(-3, 0)),
         below: const (
           Offset(1, 0),
           Offset(9, -6),
           Offset(9, 5),
           Offset(-6, 6),
         ),
         tilt: -0.035,
         key: key,
       );

  /// The one in the top right corner of the page. If it [isNarrow], a pile of
  /// cards is right beside it.
  const new corner({
    required Widget child,
    required Color accent,
    bool isNarrow = false,
    Key? key,
  }) : this(
         child: child,
         accent: accent,
         padding: const .only(left: 6),
         cut: isNarrow
             ? const (Offset(-1, -9), Offset(9, -9), Offset(9, 5), Offset(6, 1))
             : const (
                 Offset(-12, -9),
                 Offset(9, -9),
                 Offset(9, 12),
                 Offset(5, 3),
               ),
         below: isNarrow
             ? const (
                 Offset(-6, -9),
                 Offset(9, -9),
                 Offset(9, 11),
                 Offset(1, 6),
               )
             : const (
                 Offset(-20, -9),
                 Offset(9, -9),
                 Offset(9, 20),
                 Offset(-1, 9),
               ),
         key: key,
       );

  /// The one with the way back, in the top left corner.
  const new back({required Widget child, Key? key})
    : this(
        child: child,
        accent: InkColors.ink,
        padding: const .only(right: 8),
        cut: const (
          Offset(-9, -9),
          Offset(6, -9),
          Offset(-6, 0),
          Offset(-9, 4),
        ),
        below: null,
        key: key,
      );

  /// A small one for a number or a few words.
  const new tag({required Widget child, Key? key})
    : this(
        child: child,
        accent: InkColors.ink,
        padding: const .symmetric(horizontal: 9, vertical: 2),
        cut: const (Offset(3, 1), Offset(3, -2), Offset(-2, 1), Offset(-3, 3)),
        below: null,
        key: key,
      );

  /// A bright one, with ink around it.
  const new paper({required Widget child, required Color color, Key? key})
    : this(
        child: child,
        accent: InkColors.ink,
        color: color,
        padding: paperPadding,
        cut: const (Offset(5, 2), Offset(3, -3), Offset(-5, 1), Offset(-2, 3)),
        below: const (
          Offset(1, -2),
          Offset(9, -8),
          Offset(-1, 6),
          Offset(-7, 8),
        ),
        tilt: -0.035,
        key: key,
      );

  /// The words above a question.
  const new caption({required Widget child, Key? key})
    : this._flat(
        child: child,
        accent: InkColors.yellow,
        color: InkColors.white,
        padding: const .symmetric(horizontal: 14, vertical: 3),
        key: key,
      );

  /// What an [InkButton] is on. Its words can be long, so they are not turned.
  const new _flat({
    required Widget child,
    required Color accent,
    required Color color,
    bool isWaiting = false,
    EdgeInsets padding = const .symmetric(horizontal: 14, vertical: 7),
    Key? key,
  }) : this(
         child: child,
         accent: accent,
         color: color,
         isWaiting: isWaiting,
         padding: padding,
         cut: const (Offset(4, 1), Offset(2, -3), Offset(-5, 0), Offset(-2, 2)),
         below: const (
           Offset(0, -2),
           Offset(7, -6),
           Offset(-1, 5),
           Offset(-6, 6),
         ),
         key: key,
       );

  /// Around what is on a [InkPlate.paper].
  static const paperPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 8);

  static const _Cut _free = (
    Offset(8, 1),
    Offset(2, -3),
    Offset(-9, 0),
    Offset(-1, 3),
  );
  static const _Cut _freeBelow = (
    Offset(0, 2),
    Offset(11, -6),
    Offset(-4, 6),
    Offset(-10, 4),
  );

  @override
  Widget build(BuildContext context) => WaitingPulse(
    isOn: isWaiting,
    news: accent,
    builder: (context, pulse) => CustomPaint(
      painter: _PlatePainter(
        pulse: pulse,
        color: color,
        fills: fills,
        accent: accent,
        cut: _cut,
        below: _below,
        isWaiting: isWaiting,
      ),
      child: Padding(
        padding: padding,
        child: tilt == 0 ? child : Transform.rotate(angle: tilt, child: child),
      ),
    ),
  );
}

/// What a press on an [InkButton] means, which gives it its color.
enum InkButtonKind(final Color color, final Color edge, final Color text) {
  /// Does what is asked. It is the brightest.
  go(InkColors.yellow, InkColors.white, InkColors.ink),

  /// Turns it down.
  no(InkColors.ink, InkColors.coral, InkColors.white),

  /// Something else, such as another way or a look at the table.
  other(InkColors.ink, InkColors.sky, InkColors.white),
}

/// A button of cut paper, which looks the same on a mat, a panel, and a bar.
class const InkButton({
  required final VoidCallback? onPressed,
  required final Widget child,
  final InkButtonKind kind = .go,

  /// Whether the match waits for this one button, which then swells.
  final bool isWaiting = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => RealmPressable.builder(
    onPressed: onPressed,
    builder: (context, states) {
      final isOff = onPressed == null;
      final color = isOff ? InkColors.white.withValues(alpha: 0.7) : kind.text;
      final words = IconTheme.merge(
        data: IconThemeData(color: color),
        child: DefaultTextStyle(
          textAlign: .center,
          style: context.texts.label.copyWith(color: color, fontWeight: .w700),
          child: child,
        ),
      );
      final light = states.contains(WidgetState.pressed)
          ? 0.4
          : states.isEmpty
          ? 0.0
          : 0.2;
      return Container(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 80),
        padding: const .symmetric(horizontal: 6),
        // The same as around the pool, for who plays with the keyboard.
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            width: 2,
            color: context.colors.ink.withValues(
              alpha: states.contains(WidgetState.focused) ? 1 : 0,
            ),
          ),
        ),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: isOff
              ? InkPlate.tag(child: words)
              : InkPlate._flat(
                  color: Color.lerp(kind.color, InkColors.white, light)!,
                  accent: kind.edge,
                  isWaiting: isWaiting,
                  child: words,
                ),
        ),
      );
    },
  );
}

class _PlatePainter({
  required final Animation<double>? pulse,
  required final Color color,
  required final List<Color>? fills,
  required final Color accent,
  required final _Cut cut,
  required final _Cut? below,
  required final bool isWaiting,
}) extends CustomPainter {
  this : super(repaint: pulse);

  @override
  void paint(Canvas canvas, Size size) {
    Path shape(_Cut cut) => Path()
      ..addPolygon([
        cut.$1,
        size.topRight(cut.$2),
        size.bottomRight(cut.$3),
        size.bottomLeft(cut.$4),
      ], true);
    final strength = switch (pulse) {
      final pulse? => math.sin(math.pi * pulse.value),
      null => isWaiting ? 1.0 : 0.0,
    };
    // All of these are four straight lines, which are cheap in every frame.
    if (below case final below?) {
      final path = shape(below);
      final grown = 4 * strength;
      canvas
        ..drawPath(path, _line(InkColors.ink, 5 + 2 * grown))
        ..drawPath(path, Paint()..color = accent);
      if (grown > 0) canvas.drawPath(path, _line(accent, 2 * grown));
    }
    final paint = Paint()..color = color;
    if (fills case final fills?) {
      paint.shader = LinearGradient(colors: fills)
          .createShader(Offset.zero & size);
    }
    canvas.drawPath(shape(cut), paint);
  }

  // A tap beside the cards still reaches the table.
  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_PlatePainter old) =>
      old.pulse != pulse ||
      old.color != color ||
      !listEquals(old.fills, fills) ||
      old.accent != accent ||
      old.cut != cut ||
      old.below != below ||
      old.isWaiting != isWaiting;
}

Paint _line(Color color, double width) => Paint()
  ..color = color
  ..style = .stroke
  ..strokeWidth = width
  ..strokeJoin = .miter;

/// The spikes of a bang around the middle of what is painted, [reach] long.
class const InkBurst({
  required final double reach,
  final Color color = InkColors.white,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = _spikes(size.center(.zero), reach - 3, 17);
    canvas
      ..drawPath(path, _line(InkColors.ink, 6))
      ..drawPath(path, Paint()..color = color);
  }

  /// No two of them are as long, as if drawn in a hurry.
  static Path _spikes(Offset middle, double reach, int count) =>
      Path()..addPolygon([
        for (var i = 0; i < count * 2; i++)
          middle +
              Offset.fromDirection(
                i * math.pi / count - 1.4,
                reach * (i.isOdd ? 0.74 : 0.9 + 0.1 * math.sin(i * 2.7)),
              ),
      ], true);

  // A tap beside the cards still reaches the table.
  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(InkBurst old) => old.reach != reach || old.color != color;
}

/// White letters with a thick line of ink around them.
class const InkLetters({
  required final String text,
  required final TextStyle style,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      // The same again, which nobody has to hear or find twice.
      ExcludeSemantics(
        child: RichText(
          textScaler: MediaQuery.textScalerOf(context),
          text: TextSpan(
            text: text,
            // A style has either a color or this.
            style: TextStyle(
              inherit: false,
              fontFamily: style.fontFamily,
              fontSize: style.fontSize,
              fontWeight: style.fontWeight,
              height: style.height,
              leadingDistribution: style.leadingDistribution,
              textBaseline: style.textBaseline,
              foreground: Paint()
                ..color = InkColors.ink
                ..style = .stroke
                ..strokeJoin = .round
                ..strokeWidth = style.fontSize! * 0.24,
            ),
          ),
        ),
      ),
      Text(text, style: style.copyWith(color: InkColors.white)),
    ],
  );
}

/// The two powers of a battle against each other: a sword on red for the one
/// that attacks, and a shield on blue for the other.
class const BattlePlate({
  required final int attack,
  required final int defense,

  /// Who fights, for screen readers.
  required final String label,
  super.key,
}) extends StatelessWidget {
  static const size = Size(330, 56);

  @override
  Widget build(BuildContext context) {
    final style = context.texts.figure.copyWith(fontSize: 31, height: 1.1);
    Widget power(int power) => Expanded(
      child: FittedBox(
        fit: .scaleDown,
        child: InkLetters(text: '$power', style: style),
      ),
    );
    Widget sign(IconData icon) => Icon(icon, size: 26, color: InkColors.white);
    return Semantics(
      label: label,
      liveRegion: true,
      excludeSemantics: true,
      child: CustomPaint(
        painter: const _BattlePainter(),
        child: SizedBox.fromSize(
          size: size,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                sign(RealmIcons.sword),
                const SizedBox(width: 6),
                power(attack),
                SizedBox(
                  width: 58,
                  child: CustomPaint(
                    painter: const InkBurst(reach: 31),
                    child: Center(
                      child: Text(
                        'VS',
                        textScaler: .noScaling,
                        style: context.texts.name.copyWith(
                          color: InkColors.ink,
                          fontWeight: .w800,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
                ),
                power(defense),
                const SizedBox(width: 6),
                sign(RealmIcons.shield),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class const _BattlePainter() extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Size(width: w, height: h) = size;
    final seam = (Offset(w / 2 + 11, -5), Offset(w / 2 - 11, h + 4));
    final halves = [
      (
        InkColors.red,
        [const Offset(12, 1), seam.$1, seam.$2, Offset(-3, h + 2)],
      ),
      (
        InkColors.blue,
        [seam.$1, Offset(w + 4, 0), Offset(w - 11, h + 5), seam.$2],
      ),
    ];
    for (final (index, (color, corners)) in halves.indexed) {
      final path = Path()..addPolygon(corners, true);
      canvas
        ..drawPath(path, _line(InkColors.ink, 8))
        ..drawPath(path, Paint()..color = color)
        ..save()
        ..clipPath(path);
      // The dots of cheap print, smaller towards the middle.
      for (var column = 0; column < 9; column++) {
        final x = index == 0 ? column * 8.0 : w - column * 8.0;
        canvas.drawPoints(
          PointMode.points,
          [
            for (var y = column.isEven ? -4.0 : 0.0; y < h + 8; y += 8)
              Offset(x, y),
          ],
          Paint()
            ..color = InkColors.ink.withValues(alpha: 0.35)
            ..strokeCap = .round
            ..strokeWidth = 6.5 - column * 0.7,
        );
      }
      canvas.restore();
    }
    canvas.drawLine(seam.$1, seam.$2, _line(InkColors.ink, 5));
  }

  // A tap beside the cards still reaches the table.
  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_BattlePainter old) => false;
}

/// A hidden hand, held like cards, with how many there are.
class const HandFan({
  required final int count,

  /// Whether it is the hand of the side at the bottom of the table.
  required final bool isMine,

  /// Whether there is little room for it.
  final bool isSmall = false,

  /// Whether it is to be seen from further away.
  final bool isLarge = false,
  super.key,
}) extends StatelessWidget {
  /// More than these would only be thinner, and the number says how many.
  static const _most = 10;

  @override
  Widget build(BuildContext context) {
    final (card, badge, number) = isLarge
        ? (const Size(42, 59), 52.0, 26.0)
        : isSmall
        ? (const Size(27, 38), 34.0, 18.0)
        : (const Size(34, 48), 40.0, 18.0);
    final shown = math.min(count, _most);
    final middle = (shown - 1) / 2;
    return Semantics(
      container: true,
      label: 'Hand: $count',
      excludeSemantics: true,
      child: RealmTooltip(
        message: 'Hand: $count',
        child: SizedBox(
          height: card.height + (isSmall ? 12 : 24),
          child: LayoutBuilder(
            builder: (_, box) {
              // The outer cards are turned, which makes them wider.
              final room = box.maxWidth - card.width - 20;
              final step = shown < 2
                  ? 0.0
                  : math.min(15, room / (shown - 1)).toDouble();
              final left = (box.maxWidth - card.width) / 2;
              // From -1 for the first card to 1 for the last one.
              double sideOf(int i) => middle == 0 ? 0 : (i - middle) / middle;
              return Stack(
                clipBehavior: .none,
                children: [
                  for (var i = 0; i < shown; i++)
                    Positioned(
                      left: left + (i - middle) * step,
                      top:
                          4 +
                          10 * math.min(1, middle / 3) * sideOf(i) * sideOf(i),
                      child: Transform.rotate(
                        angle: sideOf(i) * math.min(0.36, middle * 0.14),
                        child: CardBackTile(
                          isMine: isMine,
                          width: card.width,
                          height: card.height,
                        ),
                      ),
                    ),
                  Positioned(
                    left: count == 0
                        ? (box.maxWidth - badge) / 2
                        : math.min(
                            left + middle * step + card.width - badge / 2 - 6,
                            box.maxWidth - badge,
                          ),
                    bottom: 0,
                    width: badge,
                    height: badge,
                    child: CustomPaint(
                      painter: InkBurst(reach: badge / 2 + 1),
                      child: Center(
                        child: Text(
                          '$count',
                          textScaler: .noScaling,
                          style: context.texts.name.copyWith(
                            color: InkColors.ink,
                            fontSize: number,
                            fontWeight: .w800,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
