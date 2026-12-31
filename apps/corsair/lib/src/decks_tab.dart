import 'dart:async';

import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_scan/corsair_scan.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';

/// The deck builder, with what it needs from other features.
class DecksTab extends StatelessWidget {
  const DecksTab({
    super.key,
    required this.catalog,
    required this.prints,
    required this.files,
    required this.onPlaySolo,
    required this.onSelectForOnline,
    required this.onGetHelp,
    required this.onBuild,
  });

  final CardCatalog catalog;
  final CardPrintRepository prints;
  final PictureFiles files;
  final void Function(DeckList deck) onPlaySolo;
  final void Function(SavedDeckDto deck) onSelectForOnline;
  final void Function(DeckList deck, GameFormat? format) onGetHelp;
  final void Function(String? leaderId, GameFormat? format) onBuild;

  @override
  Widget build(BuildContext context) => DeckBuilderScreen(
    key: ValueKey(
      'corsair_decks_${catalog.manifest.packId}_${catalog.manifest.version}',
    ),
    catalog: catalog,
    art: (_, card, fallback, alignment) => CorsairCardArt(
      card: card,
      catalog: catalog,
      fallback: fallback,
      alignment: alignment,
    ),
    onPlaySolo: onPlaySolo,
    onSelectForOnline: onSelectForOnline,
    onGetHelp: onGetHelp,
    onBuild: onBuild,
    onReadPicture: (context) => showDeckScanDialog(
      context,
      catalog: catalog,
      prints: prints,
      pick: () async => switch (await files.pick()) {
        PictureFile(:final bytes) => (bytes: bytes),
        null => null,
      },
      art: (_, card, fallback) =>
          CorsairCardArt(card: card, catalog: catalog, fallback: fallback),
    ),
    onShowMissing: (deck) => unawaited(
      showMissingCardsDialog(context, deck: deck, catalog: catalog),
    ),
  );
}

/// The ways from the catalog to the player's lists and to the statistics.
