import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_tile.dart';

/// Draws the artwork of a card, or [fallback] while there is none to show.
///
/// The app gives one to the table, because this package cannot see the
/// catalog's widgets.
typedef CardArtBuilder = Widget Function(
  BuildContext context,
  CardDefinition card,
  Widget fallback,
);

/// Gives the cards below it a [CardArtBuilder].
class CardArtScope extends InheritedWidget {
  /// Creates a scope. Without a [builder], cards show [CardFallbackArt].
  const CardArtScope({required this.builder, required super.child, super.key});

  /// Draws the artwork.
  final CardArtBuilder? builder;

  /// The builder of the closest scope.
  static CardArtBuilder? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CardArtScope>()?.builder;

  @override
  bool updateShouldNotify(CardArtScope oldWidget) =>
      builder != oldWidget.builder;
}

/// The picture of [card]: the operator's, or the one that is drawn here.
class const CardArt({
  required final CardDefinition card,

  /// Draws the artwork instead of the builder of the [CardArtScope].
  final CardArtBuilder? builder,

  /// Shown where there is no picture, instead of a drawn one.
  final Widget? fallback,

  /// Whether it loses some of its color. See [CardArtTint].
  final bool isGray = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => CardArtTint(
    color: isGray ? CardArtTint.gray : null,
    child: Builder(
      builder: (context) {
        final fallback = DecoratedBox(
          position: .foreground,
          decoration: BoxDecoration(
            color: isGray ? CardArtTint.gray : null,
            backgroundBlendMode: isGray ? .saturation : null,
          ),
          child: this.fallback ?? CardFallbackArt(card: card),
        );
        final builder = this.builder ?? CardArtScope.maybeOf(context);
        return builder?.call(context, card, fallback) ?? fallback;
      },
    ),
  );
}

/// Tells the pictures below it to lose some of their color: a [CardArtBuilder]
/// draws its picture with [maybeOf] and [BlendMode.saturation].
///
/// Something gray on top of the picture would look the same. But then a browser
/// has to read back what it has drawn, for each card in each frame, and that
/// takes a phone too long.
class CardArtTint extends InheritedWidget {
  /// Creates a tint. Without a [color], pictures stay as they are.
  const CardArtTint({required this.color, required super.child, super.key});

  /// Takes about a third of the color.
  static const gray = Color(0x59808080);

  /// What to draw a picture with.
  final Color? color;

  /// The color of the closest tint.
  static Color? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CardArtTint>()?.color;

  @override
  bool updateShouldNotify(CardArtTint oldWidget) => color != oldWidget.color;
}

/// A drawn picture in the colors of [card], with a sign for its type.
class const CardFallbackArt({required final CardDefinition card, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final brightness = RealmStyle.of(context).brightness;
    final accents = [
      for (final color in card.colors) cardColorAccent(color, brightness),
    ];
    final first = accents.firstOrNull ?? colors.leaf;
    final last = accents.lastOrNull ?? colors.leaf;
    return CustomPaint(
      painter: _WavesPainter(
        from: Color.lerp(colors.raised, first, 0.3)!,
        to: Color.lerp(colors.raised, last, 0.62)!,
        line: first.withValues(alpha: 0.4),
        seed:
            card.printedId.codeUnits.fold(7, (hash, unit) => hash * 31 + unit) %
            997,
      ),
      child: Center(
        child: FractionallySizedBox(
          widthFactor: 0.56,
          heightFactor: 0.56,
          child: FittedBox(
            child: Icon(switch (card.type) {
              .leader => RealmIcons.shieldStar,
              .character => RealmIcons.sword,
              .event => RealmIcons.sparkle,
              .stage => RealmIcons.castleTurret,
            }, color: Color.lerp(first, colors.ink, 0.35)),
          ),
        ),
      ),
    );
  }
}

/// A slope of light with rolling lines, a little different for each card.
class const _WavesPainter({
  required final Color from,
  required final Color to,
  required final Color line,
  required final int seed,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Size(:width, :height) = size;
    final area = Offset.zero & size;
    canvas
      ..clipRect(area)
      ..drawRect(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: seed.isEven ? .topLeft : .topRight,
            end: seed.isEven ? .bottomRight : .bottomLeft,
            colors: [from, to],
          ).createShader(area),
      );
    final stroke = Paint()
      ..color = line
      ..style = .stroke
      ..strokeWidth = 1.2;
    final swell = height * (0.12 + seed % 5 * 0.03);
    for (var i = 0; i < 5; i++) {
      final y = height * (0.1 + i * 0.24);
      canvas.drawPath(
        Path()
          ..moveTo(0, y)
          ..cubicTo(
            width * (0.2 + seed % 7 * 0.04),
            y - swell,
            width * (0.5 + seed % 3 * 0.08),
            y + swell,
            width,
            y - swell / 2,
          ),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_WavesPainter old) =>
      from != old.from || to != old.to || line != old.line || seed != old.seed;
}
