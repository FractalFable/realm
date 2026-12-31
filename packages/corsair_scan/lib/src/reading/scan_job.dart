import 'dart:convert';
import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_vision/corsair_vision.dart';

/// All that another thread needs to read the deck in a picture. It has only
/// texts, numbers, and bytes, which every kind of thread can send.
class const ScanJob({
  /// The size of the picture, and four bytes for each pixel.
  required final int width,
  required final int height,
  required final Uint8List rgba,

  /// The cards that may be in it, from [cardsAsText].
  required final String cards,

  /// How many cards a deck has, or `null` if that may differ.
  required final int? deckSize,

  /// What [CardPrints.toBytes] wrote, or `null` without pictures of cards.
  required final Uint8List? prints,
}) {
  /// Reads the deck. This takes a few seconds.
  List<ReadCard> run() => DeckReader(
    cards: [
      for (final card in jsonDecode(cards) as List)
        if (card case [
          final String id,
          final String name,
          final bool isLeader,
          final List<Object?> digits,
        ])
          ReadableCard(
            id: id,
            name: name,
            isLeader: isLeader,
            digits: digits.cast<int>().toSet(),
          ),
    ],
    prints: prints == null ? null : CardPrints.fromBytes(prints!),
    deckSize: deckSize,
  ).read(Raster.fromRgba(width, height, rgba));

  /// The cards of [catalog], for [cards].
  static String cardsAsText(CardCatalog catalog) => jsonEncode([
    for (final card in catalog.manifest.cards)
      [
        card.id,
        card.name,
        card.type == .leader,
        [
          for (final printed in [
            card.cost,
            card.life,
            // Only its first digit stands alone, as in "5000".
            if (card.power case final power?) power ~/ 1000,
            card.counter ~/ 1000,
          ].nonNulls)
            if (printed > 0 && printed < 10) printed,
        ],
      ],
  ]);
}

/// A [ScanJob] that somebody works on. Whoever does not need it any more stops
/// it.
typedef RunningScan = ({Future<List<ReadCard>> cards, void Function() stop});

/// Starts a [ScanJob] on another thread, so that the app stays free.
typedef StartScan = RunningScan Function(ScanJob job);
