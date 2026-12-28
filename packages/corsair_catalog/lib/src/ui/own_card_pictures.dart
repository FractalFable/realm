import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';

/// Gives the cards below it the pictures that the player has chosen instead of
/// those that come with the cards.
class const OwnCardPictures({
  /// The player's own picture for a card, or `null` for the original.
  required final ImageProvider? Function(CardDefinition card) pictureOf,

  /// The buttons to choose one, below the details of a card.
  required final Widget Function(CardDefinition card) actionsFor,
  required super.child,
  super.key,
}) extends InheritedWidget {
  /// The closest ones, or `null` if there are none.
  static OwnCardPictures? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OwnCardPictures>();

  @override
  bool updateShouldNotify(OwnCardPictures oldWidget) => true;
}
