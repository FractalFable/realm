import 'dart:async';

import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Whether there is a picture for [card], from the pack or of the player.
bool _hasPicture(
  BuildContext context,
  CardDefinition card,
  CardCatalog catalog,
) =>
    catalog.imageUriFor(card) != null ||
    CardPicturesScope.maybeOf(context)?.imageOf(CardPictures.numberOf(card)) !=
        null;

/// The whole picture of [card], or a drawn one with its text.
class const ModeCard(
  final CardDefinition card, {
  required final CardCatalog catalog,
  final bool isLarge = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    void open() =>
        unawaited(CardDetailSheet.show(context, card: card, catalog: catalog));
    return _hasPicture(context, card, catalog)
        ? AspectRatio(
            aspectRatio: cardAspectRatio,
            child: CorsairCardTile(card: card, catalog: catalog, onTap: open),
          )
        : CorsairCardFrame(
            card: card,
            catalog: catalog,
            compact: !isLarge,
            showsAllText: isLarge,
            onTap: open,
          );
  }
}

/// Only the picture of a small card, as wide as its place, for what has an
/// action of its own. It needs a [CardArtScope].
class const CardThumbnail(
  final CardDefinition card, {
  required final CardCatalog catalog,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) =>
        LargeCard(definition: card, words: catalog.words, width: box.maxWidth),
  );
}

/// A card for a place where many have to be in sight. The mouse pointer or a
/// tap makes it large. It needs a [CardPreviewHost] and a [CardArtScope].
class const SmallCard(
  final CardDefinition card, {
  required final CardCatalog catalog,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      label: card.nameWithId,
      child: PreviewOnHover(
        card: PreviewedCard(definition: card, words: catalog.words),
        child: RealmPressable(
          onPressed: () => unawaited(
            CardDetailSheet.show(context, card: card, catalog: catalog),
          ),
          child: ExcludeSemantics(child: CardThumbnail(card, catalog: catalog)),
        ),
      ),
    ),
  );
}

/// The whole picture of [card], with what its upgrades change on top of it.
class const VoyageCard(
  final CardDefinition card, {
  required final CardCatalog catalog,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final words = catalog.words;
    Widget art(BuildContext context, CardDefinition card, Widget fallback) =>
        CorsairCardArt(card: card, catalog: catalog, fallback: fallback);
    // The drawn frame has all numbers and more text than a drawn picture.
    if (!_hasPicture(context, card, catalog)) {
      return ModeCard(card, catalog: catalog, isLarge: true);
    }
    return MergeSemantics(
      child: RealmPressable(
        onPressed: () => unawaited(
          showCardInspectorDialog(
            context,
            definition: card,
            words: words,
            artBuilder: art,
          ),
        ),
        child: LayoutBuilder(
          builder: (_, box) => LargeCard(
            definition: card,
            words: words,
            width: box.maxWidth,
            artBuilder: art,
          ),
        ),
      ),
    );
  }
}
