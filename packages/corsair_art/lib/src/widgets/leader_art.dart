import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';

/// Draws the artwork of a card, or [fallback] while there is none to show.
/// [alignment] is the part that shows where the place is not as high as a card.
///
/// The app gives one to the features, because they cannot see the widgets of
/// the catalog.
typedef LeaderArtBuilder = Widget Function(
  BuildContext context,
  CardDefinition card,
  Widget fallback,
  Alignment alignment,
);
