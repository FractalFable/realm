import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// What stands for [color] on a page that is as light as [brightness] says, for
/// stripes, dots, and pictures. Not every one of them is dark or light enough
/// for text.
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
      (.black, .dark) => const Color(0xFF90A4AE),
      (.yellow, .light) => const Color(0xFFF9A825),
      (.yellow, .dark) => const Color(0xFFFFCA28),
    };

/// The color of text on the [cardColorAccent] of a light page.
Color cardColorOnAccent(CardColor color) =>
    color == .yellow ? const Color(0xFF1A1400) : const Color(0xFFFFFFFF);

/// The name of [color], as in `Red`.
String cardColorLabel(CardColor color) =>
    '${color.name[0].toUpperCase()}${color.name.substring(1)}';

/// The names of [colors], as in `Red / Blue`, always in the same order.
String cardColorsLabel(Iterable<CardColor> colors) =>
    CardColor.values.where(colors.contains).map(cardColorLabel).join(' / ');

/// A dot in the color of a card. The name of the color stands beside it.
class const CardColorDot({
  required final CardColor color,
  final double size = 10,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: cardColorAccent(color, RealmStyle.of(context).brightness),
          shape: .circle,
        ),
      ),
    ),
  );
}
