import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_vision/corsair_vision.dart';

/// All that another thread needs to read the deck in a picture. It has only
/// texts, numbers, and bytes, because everything goes there as text.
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

  /// Whether it shows an order or a wants list of Cardmarket, and no deck.
  final bool isMarket = false,
}) {
  /// Reads what [toPieces] wrote.
  factory ScanJob.fromText(String text) {
    final [head, rgba, prints] = text.split('\n');
    final json = jsonDecode(head) as Map<String, Object?>;
    return ScanJob(
      width: json['width']! as int,
      height: json['height']! as int,
      rgba: base64Decode(rgba),
      cards: json['cards']! as String,
      deckSize: json['deckSize'] as int?,
      isMarket: json['isMarket']! as bool,
      prints: prints.isEmpty ? null : base64Decode(prints),
    );
  }

  /// This as text. A picture is large, so each piece is only made when somebody
  /// asks for it.
  Iterable<String> toPieces() sync* {
    yield jsonEncode({
      'width': width,
      'height': height,
      'cards': cards,
      'deckSize': deckSize,
      'isMarket': isMarket,
    });
    for (final bytes in [rgba, prints ?? Uint8List(0)]) {
      yield '\n';
      // Three bytes are four letters, so the pieces fit together.
      const length = 3 << 15;
      for (var i = 0; i < bytes.length; i += length) {
        yield base64Encode(
          Uint8List.sublistView(bytes, i, min(i + length, bytes.length)),
        );
      }
    }
  }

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

  /// Reads the order or wants list, or gives `null` if it shows neither. This
  /// takes a few seconds.
  MarketPage? runMarket() => MarketReader([
    for (final card in jsonDecode(cards) as List)
      if (card case [final String id, final String name, ...])
        (id: id, name: name),
  ]).read(Raster.fromRgba(width, height, rgba));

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

/// Starts with a [ScanJob] and answers the only question with each card, or with
/// the page of Cardmarket.
void Function(Map<String, Object?> question) readPicture(
  String job,
  void Function(Map<String, Object?> json) answer,
) => (_) {
  final scan = ScanJob.fromText(job);
  if (scan.isMarket) {
    if (scan.runMarket() case final page?) answer(page.toJson());
    return;
  }
  for (final card in scan.run()) {
    answer(card.toJson());
  }
};
