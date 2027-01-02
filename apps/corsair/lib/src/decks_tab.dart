import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_scan/corsair_scan.dart';
import 'package:flutter/widgets.dart';

import 'leader_art.dart';
import 'market_tab.dart';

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
    art: leaderArtOf(catalog),
    onPlaySolo: onPlaySolo,
    onSelectForOnline: onSelectForOnline,
    onGetHelp: onGetHelp,
    onBuild: onBuild,
    onReadPicture: (context) => showDeckScanDialog(
      context,
      catalog: catalog,
      prints: prints,
      pick: pickFrom(files),
      art: scanArtOf(catalog),
    ),
    onShowMissing: (deck) => unawaited(
      showMissingCardsDialog(context, deck: deck, catalog: catalog),
    ),
  );
}
