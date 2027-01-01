import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// The name of [attribute], as in `Wisdom`.
String cardAttributeLabel(CardAttribute attribute) => switch (attribute) {
  .strike => 'Strike',
  .slash => 'Slash',
  .ranged => 'Ranged',
  .special => 'Special',
  .wisdom => 'Wisdom',
};

/// The [attributes] of a card, always in the same order.
List<CardAttribute> sortedAttributes(Iterable<CardAttribute> attributes) => [
  for (final attribute in CardAttribute.values)
    if (attributes.contains(attribute)) attribute,
];

/// The round sign of [attribute], as beside the power of a printed card. It has
/// the same colors in light and dark, like the pictures of cards around it, and
/// a drawing of its own, so that nobody needs the colors.
///
/// It says nothing to a screen reader: the name has to be near it, or in the
/// label of the card.
class const AttributeSign(
  final CardAttribute attribute, {
  required final double size,
  super.key,
}) extends StatelessWidget {
  static const _light = Color(0xFFFFFFFF);

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (attribute) {
      .strike => (const Color(0xFF9A5B00), RealmIcons.handFistFilled),
      .slash => (const Color(0xFF1565C0), RealmIcons.swordFilled),
      .ranged => (const Color(0xFFC62828), RealmIcons.crosshairFilled),
      .special => (const Color(0xFF7B2C96), RealmIcons.sparkleFilled),
      .wisdom => (const Color(0xFF1B7A3D), RealmIcons.brainFilled),
    };
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: .center,
        decoration: BoxDecoration(
          shape: .circle,
          color: color,
          border: Border.all(color: _light, width: size * 0.06),
        ),
        child: Icon(icon, size: size * 0.66, color: _light),
      ),
    );
  }
}

/// The [attributes] of a card in words, each with its [AttributeSign].
class const AttributeNames(
  final Iterable<CardAttribute> attributes, {
  required final TextStyle style,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 14,
    runSpacing: 4,
    children: [
      for (final attribute in sortedAttributes(attributes))
        Row(
          mainAxisSize: .min,
          spacing: 6,
          children: [
            AttributeSign(
              attribute,
              size: MediaQuery.textScalerOf(context)
                  .scale((style.fontSize ?? 14) * 1.3),
            ),
            Flexible(child: Text(cardAttributeLabel(attribute), style: style)),
          ],
        ),
    ],
  );
}
