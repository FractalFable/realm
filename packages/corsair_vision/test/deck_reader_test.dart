import 'package:corsair_vision/corsair_vision.dart';
import 'package:test/test.dart';

import 'pictures.dart';

void main() {
  final prints = printsOf(60);
  final cards = cardsOf(60);
  List<ReadCard> read(Drawing page, {int? deckSize, int known = 60}) =>
      DeckReader(
        cards: cards,
        prints: known == 60 ? prints : printsOf(known),
        deckSize: deckSize,
      ).read(page.raster);

  test('finds a Leader and each card, and counts those that repeat', () {
    final page = Drawing(760, 500)..put(cardPicture(0), 20, 20);
    // Three of one, two of the next, and so on, as a grid of single cards.
    const numbers = [11, 11, 11, 24, 24, 35, 47, 47, 52, 59];
    for (final (i, number) in numbers.indexed) {
      page.put(cardPicture(number), 150 + i % 5 * 112, 20 + i ~/ 5 * 160);
    }
    final found = read(page, deckSize: numbers.length);
    expect(
      {for (final card in found) card.cardId: card.copies},
      {
        'TST-0': 1,
        'TST-11': 3,
        'TST-24': 2,
        'TST-35': 1,
        'TST-47': 2,
        'TST-52': 1,
        'TST-59': 1,
      },
    );
    expect(
      found.every((card) => card.isCardSure && card.areCopiesSure),
      isTrue,
    );
    final Area(:left, :top, :width) = found.last.area;
    expect(left, closeTo(150 + 4 * 112, 3));
    expect(top, closeTo(180, 3));
    expect(width, closeTo(100, 4));
  });

  test('says where the picture does not tell the number of copies', () {
    final page = Drawing(760, 340);
    for (var i = 0; i < 6; i++) {
      page.put(cardPicture(10 + i), 20 + i * 112, 60);
    }
    final found = read(page, deckSize: 50);
    expect(found, hasLength(6));
    expect(found.every((card) => card.isCardSure), isTrue);
    expect(found.any((card) => card.areCopiesSure), isFalse);
  });

  test('counts the cards of a stack', () {
    final page = Drawing(760, 420);
    const copies = [4, 3, 4, 2, 4, 1];
    for (final (i, count) in copies.indexed) {
      for (var one = 0; one < count; one++) {
        page.put(cardPicture(20 + i), 20 + i * 120, 40 + one * 22);
      }
    }
    final found = read(page, deckSize: 18);
    expect([for (final card in found) card.copies], unorderedEquals(copies));
    expect(found.every((card) => card.areCopiesSure), isTrue);
  });

  test('keeps the place of a card that it does not know', () {
    final page = Drawing(760, 340);
    for (var i = 0; i < 6; i++) {
      page.put(cardPicture(i == 3 ? 55 : 10 + i), 20 + i * 112, 60);
    }
    final found = read(page, known: 50);
    final unsure = found.where((card) => !card.isCardSure).single;
    expect(unsure.area.left, closeTo(20 + 3 * 112, 4));
    expect(found.where((card) => card.isCardSure), hasLength(5));
  });

  test('is sure of no number when it does not know the size of the deck', () {
    final page = Drawing(760, 340);
    for (var i = 0; i < 6; i++) {
      page.put(cardPicture(10 + i), 20 + i * 112, 60);
    }
    expect(read(page).any((card) => card.areCopiesSure), isFalse);
  });

  test('is not sure of a card when an unlisted one is more like it', () {
    final page = Drawing(760, 340);
    for (var i = 0; i < 6; i++) {
      page.put(cardPicture(10 + i), 20 + i * 112, 60);
    }
    final found = DeckReader(
      cards: [
        for (final card in cards)
          if (card.id != 'TST-13') card,
      ],
      prints: prints,
    ).read(page.raster);
    final unsure = [
      for (final card in found)
        if (!card.isCardSure) card,
    ];
    expect(found.where((card) => card.isCardSure), hasLength(5));
    expect(unsure.single.area.left, closeTo(20 + 3 * 112, 4));
  });

  test('knows cards with a word across them, which the prints lack', () {
    final page = Drawing(760, 340);
    for (var i = 0; i < 6; i++) {
      page
        ..put(cardPicture(10 + i), 20 + i * 112, 60)
        // Thick letters look like a light band from afar.
        ..fill(20 + i * 112 + 4, 116, 92, 26, 0xE8E8E8);
    }
    final found = read(page);
    expect(
      [for (final card in found) card.cardId],
      [for (var i = 0; i < 6; i++) 'TST-${10 + i}'],
    );
    expect(found.every((card) => card.isCardSure), isTrue);
  });

  test('is not sure of another card when the one with a word is missing', () {
    final page = Drawing(760, 340);
    for (var i = 0; i < 6; i++) {
      page
        ..put(cardPicture(i < 3 ? 10 + i : 70 + i), 20 + i * 112, 60)
        ..fill(20 + i * 112 + 4, 116, 92, 26, 0xE8E8E8);
    }
    final found = read(page);
    expect(
      [
        for (final card in found)
          if (card.isCardSure) card.cardId,
      ],
      ['TST-10', 'TST-11', 'TST-12'],
    );
  });

  test('skips an Energy card, which is no card of the deck', () {
    final page = Drawing(760, 340);
    for (var i = 0; i < 6; i++) {
      page.put(cardPicture(i == 5 ? 99 : 10 + i), 20 + i * 112, 60);
    }
    final found = DeckReader(
      cards: cards,
      prints: CardPrints([
        for (final (id, number) in [
          for (var i = 0; i < 60; i++) ('TST-$i', i),
          (energyPrint, 99),
        ])
          (
            id,
            Printer(cardPicture(number).raster).of(const Area(0, 0, 100, 140)),
          ),
      ]),
      deckSize: 5,
    ).read(page.raster);
    expect(
      [for (final card in found) card.cardId],
      [for (var i = 0; i < 5; i++) 'TST-${10 + i}'],
    );
    expect(found.every((card) => card.areCopiesSure), isTrue);
  });

  test('reads the digits on the cards', () {
    const copies = [4, 3, 1, 2, 4, 3];
    final page = Drawing(1500, 440);
    for (final (i, count) in copies.indexed) {
      page
        ..put(cardPicture(30 + i).times(2), 20 + i * 240, 60)
        ..fill(20 + i * 240 + 130, 260, 60, 60, 0x101010)
        ..write('$count', 20 + i * 240 + 146, 270, 38, color: 0xFFFFFF);
    }
    final found = read(page, deckSize: 17);
    expect([for (final card in found) card.copies], copies);
    expect(found.every((card) => card.areCopiesSure), isTrue);
  });

  /// Cards with these [copies] on them.
  Drawing numbered(List<int> copies) {
    final page = Drawing(1740, 440, color: 0x708090);
    for (final (i, count) in copies.indexed) {
      page
        ..put(cardPicture(30 + i).times(2), 20 + i * 240, 60)
        ..fill(20 + i * 240 + 130, 260, 60, 60, 0x101010)
        ..write('$count', 20 + i * 240 + 146, 270, 38, color: 0xFFFFFF);
    }
    return page;
  }

  test('takes no QR code beside the cards for one of them', () {
    final page = numbered([4, 3, 1, 2, 4, 3])..put(codePicture(9), 1455, 60);
    // Also where the numbers do not add up.
    for (final size in [17, 50]) {
      final found = read(page, deckSize: size);
      expect([for (final card in found) card.copies], [4, 3, 1, 2, 4, 3]);
      expect(found.every((card) => card.isCardSure), isTrue);
    }
  });

  test('keeps an unclear card that touches a QR code', () {
    final page = numbered([4, 3, 1, 2, 4, 3])
      ..put(codePicture(3), 1651, 60)
      ..put(cardPicture(70).times(2), 1460, 60);
    final found = read(page, deckSize: 50);
    expect(found, hasLength(7));
    expect(found.where((card) => !card.isCardSure), hasLength(1));
  });

  test('keeps an unclear card with a small QR code on it', () {
    final page = numbered([4, 3, 1, 2, 4, 3])
      ..put(cardPicture(70).times(2), 1460, 60)
      ..put(codePicture(3), 1510, 130);
    final found = read(page, deckSize: 50);
    expect(found, hasLength(7));
    expect(found.where((card) => !card.isCardSure), hasLength(1));
  });

  test('leaves out what has no number if the others make a full deck', () {
    final page = numbered([4, 3, 1, 2, 4, 3])
      ..put(cardPicture(70).times(2), 1460, 60);
    final found = read(page, deckSize: 17);
    expect([for (final card in found) card.copies], [4, 3, 1, 2, 4, 3]);
    expect(found.every((card) => card.areCopiesSure), isTrue);
    expect(read(page, deckSize: 20), hasLength(7));
  });

  test('leaves out no card that it knows', () {
    final page = numbered([4, 3, 1, 2, 4, 3])
      ..put(cardPicture(41).times(2), 1460, 60);
    final found = read(page, deckSize: 17);
    expect(found, hasLength(7));
    expect(found.last.areCopiesSure, isFalse);
  });

  test('reads a list', () {
    const rows = {
      'TST-0': 1,
      'TST-11': 4,
      'TST-23': 3,
      'TST-34': 2,
      'TST-40': 4,
    };
    final page = Drawing(420, 260);
    for (final (i, MapEntry(:key, :value)) in rows.entries.indexed) {
      page.write('${value}X $key', 20, 20 + i * 44, 24);
    }
    final found = read(page, deckSize: 13);
    expect({for (final card in found) card.cardId: card.copies}, rows);
    expect(
      found.every((card) => card.isCardSure && card.areCopiesSure),
      isTrue,
    );
  });

  test('gives up on a picture with far too many shapes', () {
    final page = Drawing(1400, 1400);
    for (var y = 0; y < 1400; y += 13) {
      for (var x = 0; x < 1400; x += 13) {
        page.fill(x, y, 6, 6, 0x101010);
      }
    }
    expect(read(page, deckSize: 50).where((card) => card.isCardSure), isEmpty);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('finds nothing where nothing is', () {
    expect(read(Drawing(400, 300)), isEmpty);
    expect(read(Drawing(3, 2)), isEmpty);
    expect(read(Drawing(400, 300)..fill(50, 50, 200, 100, 0x3366AA)), isEmpty);
  });

  test('a card stays the same as JSON', () {
    const card = ReadCard(
      cardId: 'TST-1',
      copies: 3,
      isCardSure: true,
      areCopiesSure: false,
      area: Area(1.5, 2, 30, 42),
      others: ['TST-2'],
    );
    final copy = ReadCard.fromJson(card.toJson());
    expect(copy.toJson(), card.toJson());
  });
}
