import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_scan/corsair_scan.dart';
import 'package:flutter/widgets.dart';

/// Lets the player choose one of [files].
PickPicture pickFrom(PictureFiles files) =>
    () async => switch (await files.pick()) {
      PictureFile(:final bytes) => (bytes: bytes),
      null => null,
    };

/// The pictures of the cards of [catalog].
ScanArtBuilder scanArtOf(CardCatalog catalog) =>
    (_, card, fallback) =>
        CorsairCardArt(card: card, catalog: catalog, fallback: fallback);

/// Orders and wants lists, with what they need from other features.
class const MarketTab({
  required final CardCatalog catalog,
  required final PictureFiles files,
  required final VoidCallback onBack,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => MarketScreen(
    catalog: catalog,
    pick: pickFrom(files),
    art: scanArtOf(catalog),
    onBack: onBack,
  );
}
