import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';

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
