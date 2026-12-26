import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Decorative accent color for a [CardColor] (used for non-text dots and
/// stripes; text always uses theme [RealmColors] foregrounds for contrast).
Color cardColorAccent(CardColor color, Brightness brightness) =>
    switch ((color, brightness)) {
      (.red, .light) => const Color(0xFFC62828),
      (.red, .dark) => const Color(0xFFEF5350),
      (.green, .light) => const Color(0xFF2E7D32),
      (.green, .dark) => const Color(0xFF66BB6A),
      (.blue, .light) => const Color(0xFF1565C0),
      (.blue, .dark) => const Color(0xFF42A5F5),
      (.purple, .light) => const Color(0xFF6A1B9A),
      (.purple, .dark) => const Color(0xFFAB47BC),
      (.black, .light) => const Color(0xFF37474F),
      (.black, .dark) => const Color(0xFFB0BEC5),
      (.yellow, .light) => const Color(0xFFF9A825),
      (.yellow, .dark) => const Color(0xFFFFD54F),
    };

/// Human-readable label for [color].
String cardColorLabel(CardColor color) => switch (color) {
  .red => 'Red',
  .green => 'Green',
  .blue => 'Blue',
  .purple => 'Purple',
  .black => 'Black',
  .yellow => 'Yellow',
};

/// Human-readable label for [type].
String cardTypeLabel(CardType type) => switch (type) {
  .leader => 'Leader',
  .character => 'Character',
  .event => 'Event',
  .stage => 'Stage',
};

/// Human-readable label for [keyword].
String cardKeywordLabel(CardKeyword keyword) => switch (keyword) {
  .rush => 'Rush',
  .blocker => 'Blocker',
  .doubleAttack => 'Double Attack',
  .banish => 'Banish',
  .evasive => 'Evasive',
  .steadfast => 'Steadfast',
};

/// Small decorative dot representing one [CardColor].
class CardColorDot extends StatelessWidget {
  /// Creates a color dot for [color].
  const CardColorDot({required this.color, super.key, this.size = 10});

  /// Card color to visualize.
  final CardColor color;

  /// Diameter of the dot in logical pixels.
  final double size;

  @override
  Widget build(BuildContext context) {
    final brightness = RealmStyle.of(context).brightness;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: cardColorAccent(color, brightness),
            shape: .circle,
          ),
        ),
      ),
    );
  }
}
