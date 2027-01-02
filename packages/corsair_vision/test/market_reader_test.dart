import 'package:corsair_vision/corsair_vision.dart';
import 'package:test/test.dart';

import 'pictures.dart';

typedef _At = (double left, double top, String text);

void main() {
  final reader = MarketReader(const [
    (id: 'EX01-001', name: 'Example Captain'),
    (id: 'EX01-002', name: 'Deckhand'),
    (id: 'EX01-014', name: 'Harbor Watch'),
    (id: 'EX02-014', name: 'Harbor Watch'),
    (id: 'EX02-031', name: 'Broadside'),
    (id: 'EX02-032', name: 'A Long Name That Takes Two Lines'),
  ]);

  /// Reads the same texts in all three sizes, or others in one of them.
  MarketPage? read(List<_At> texts, {Map<int, List<_At>> only = const {}}) =>
      reader.readLines([
        for (var reading = 0; reading < 3; reading++)
          for (final (left, top, text) in [...texts, ...?only[reading]])
            (
              text: text,
              area: Area(left, top, text.length * 8, 14),
              reading: reading,
            ),
      ]);

  /// A row of an order, as it stands on the page.
  List<_At> ordered(
    double top,
    String copies,
    String name,
    String info,
    String price, {
    String? box,
  }) => [
    (10, top, 'T9] $copies X $name'),
    (600, top, info),
    (900, top, price),
    (1000, top, box ?? copies),
    (1060, top, '8'),
  ];

  const head = <_At>[
    (10, 0, 'CONTENTS'),
    (200, 0, '3 ARTICLES'),
    (10, 20, 'ARTICLE VALUE'),
    (200, 20, '4,25 6'),
  ];

  test('reads an order, and what Cardmarket says about it', () {
    final page = read([
      ...head,
      ...ordered(80, '2', 'DECKHAND (EX01-002) (V.1)', '#002 EX01UC', '2,00 6'),
      // The name takes two lines, and so does the number beside the set.
      (10, 150, '9) 1 X'),
      (60, 140, 'A LONG NAME THAT TAKES'),
      (60, 160, 'TWO LINES (EX02-032)'),
      (600, 140, '#EX02-'),
      (640, 160, '032'),
      (700, 150, 'EX03R'),
      (900, 150, '025 6'),
      (1000, 150, '1'),
    ])!;
    expect(page.kind, MarketPageKind.order);
    expect(page.isStart, isTrue);
    expect((page.statedCopies, page.statedCents), (3, 425));
    expect(
      [
        for (final row in page.rows)
          (row.cardId, row.version, row.copies, row.cents, row.doubts.isEmpty),
      ],
      [('EX01-002', 1, 2, 200, true), ('EX02-032', null, 1, 25, true)],
    );
  });

  Set<MarketDoubt> doubtsOf(List<_At> row) => read(row)!.rows.single.doubts;

  test('doubts what does not agree', () {
    const name = 'DECKHAND (EX01-002)';
    expect(doubtsOf(ordered(80, '2', name, '#002 EX01', '1,00 6')), isEmpty);
    expect(doubtsOf(ordered(80, '2', name, '#002 EX01', '1,00 6', box: '7')), {
      MarketDoubt.copies,
    });
    // A name that fits neither number.
    expect(
      doubtsOf(ordered(80, '2', 'GALLEON (EX01-002)', '#002 EX01', '1,00 6')),
      {MarketDoubt.card},
    );
    // Two cards with the same name: nothing says which number is right.
    final twins = read(
      ordered(80, '2', 'HARBOR WATCH (EX01-014)', '#014 EX02', '1,00 6'),
    )!.rows.single;
    expect(twins.doubts, {MarketDoubt.card});
    expect({twins.cardId, ...twins.others}, {'EX01-014', 'EX02-014'});
    expect(doubtsOf(ordered(80, '2', '$name (V?)', '#002 EX01', '1,00 6')), {
      MarketDoubt.version,
    });
  });

  test('goes by the name when the number was read wrong', () {
    final row = read(
      ordered(80, '2', 'DECKHAND (EX02-031)', '#002 EX01', '1,00 6'),
    )!.rows.single;
    expect(row.cardId, 'EX01-002');
    expect(row.doubts, isEmpty);
  });

  test('keeps a row whose card is not known', () {
    final page = read([
      ...head,
      ...ordered(80, '2', 'GALLEON (EX09-001)', '#001 EX09', '1,00 6'),
    ])!;
    final row = page.rows.single;
    expect((row.cardId, row.copies), (null, 2));
    expect(row.doubts, {MarketDoubt.card});
  });

  List<_At> wanted(double top, String copies, String name) => [
    (100, top, copies),
    (160, top, name),
    (600, top, 'NM'),
  ];

  test('reads a wants list', () {
    final page = read([
      (0, 0, '2 WANTS'),
      (80, 0, '7 CARDS'),
      (100, 30, '4 X'),
      (700, 30, 'BUY PRICE X'),
      ...wanted(60, '3', 'DECKHAND (EX01-002) (V.2)'),
      (100, 100, '4'),
      (160, 90, 'A LONG NAME THAT TAKES'),
      (160, 110, 'TWO LINES (EX02-032)'),
    ])!;
    expect(page.kind, MarketPageKind.wants);
    expect(page.isStart, isTrue);
    expect((page.statedRows, page.statedCopies), (2, 7));
    expect(
      [
        for (final row in page.rows)
          (row.cardId, row.version, row.copies, row.doubts.isEmpty),
      ],
      [('EX01-002', 2, 3, true), ('EX02-032', null, 4, true)],
    );
  });

  test(
    'a wants list without its size is one too, and goes on further down',
    () {
      final cut = read([
        (700, 0, 'BUY PRICE X'),
        ...wanted(60, '3', 'DECKHAND (EX01-002)'),
      ])!;
      expect((cut.isStart, cut.statedRows), (true, null));
      final more = read(wanted(0, '3', 'DECKHAND (EX01-002)'))!;
      expect((more.kind, more.isStart), (MarketPageKind.wants, false));
    },
  );

  test('loses no row when a sign beside it looks like a number', () {
    // A tall camera between the first two rows.
    final page = reader.readLines([
      (text: '21', area: const Area(40, 44, 20, 36), reading: 0),
      for (var reading = 0; reading < 3; reading++)
        for (final (i, name) in const [
          'DECKHAND (EX01-002)',
          'BROADSIDE (EX02-031)',
          'EXAMPLE CAPTAIN (EX01-001)',
        ].indexed) ...[
          (text: '4', area: Area(100, 40 + i * 30, 8, 12), reading: reading),
          (text: name, area: Area(160, 40 + i * 30, 200, 14), reading: reading),
        ],
    ])!;
    expect([for (final row in page.rows) row.copies], [4, 4, 4]);
  });

  test('a want whose copies cannot be read stays, as a doubt', () {
    final page = read([
      ...wanted(0, '3', 'DECKHAND (EX01-002)'),
      (160, 60, 'BROADSIDE (EX02-031)'),
    ])!;
    expect(page.rows.last.cardId, 'EX02-031');
    expect(page.rows.last.copies, 0);
    expect(page.rows.last.doubts, {MarketDoubt.copies});
  });

  test('a picture of something else is nothing', () {
    expect(read([(0, 0, 'HARBOR NEWS'), (0, 30, '12')]), isNull);
    expect(reader.read(Drawing(80, 60).raster), isNull);
  });

  test('reads the signs in a picture itself', () {
    final numbers = MarketReader(const [(id: 'TEST-001', name: 'Tests')]);
    final picture = Drawing(420, 120)
      ..write('4', 20, 40, 15)
      ..write('TEST (TEST-001)', 80, 40, 15);
    final row = numbers.read(picture.raster)!.rows.single;
    expect((row.cardId, row.copies), ('TEST-001', 4));
  });

  test('a page survives the way to another thread', () {
    final page = read([
      ...head,
      ...ordered(80, '2', 'GALLEON (EX09-001)', '#001 EX09', '1,00 6'),
      ...ordered(120, '1', 'DECKHAND (EX01-002)', '#002 EX01', '0,25 6'),
    ])!;
    expect(MarketPage.fromJson(page.toJson()).toJson(), page.toJson());
  });

  test('reads prices from a thousand on', () {
    final page = read([
      (10, 20, 'ARTICLE VALUE'),
      (200, 20, '2.469,12 6'),
      // What the post costs is no card.
      (400, 20, 'TRACKED LETTER (6,85 6)'),
      ...ordered(80, '2', 'DECKHAND (EX01-002)', '#002 EX01', '1.234,56 6'),
    ])!;
    expect(page.statedCents, 246912);
    expect(page.rows.single.cents, 123456);
  });

  test('an ordered card whose copies cannot be read stays, as a doubt', () {
    final page = read([
      ...head,
      ...ordered(80, '2', 'DECKHAND (EX01-002)', '#002 EX01', '1,00 6'),
      (60, 140, 'BROADSIDE (EX02-031)'),
      (600, 140, '#031 EX02'),
      (900, 140, '1,00 6'),
      (60, 200, 'GALLEON (EX09-001)'),
      ...ordered(260, '120', 'DECKHAND (EX01-002)', '#002 EX01', '1,00 6'),
    ])!;
    expect(
      [
        for (final row in page.rows)
          (row.cardId, row.copies, row.doubts.contains(MarketDoubt.copies)),
      ],
      [
        ('EX01-002', 2, false),
        ('EX02-031', 0, true),
        (null, 0, true),
        ('EX01-002', 120, false),
      ],
    );
  });

  test('keeps a second want of a card, and one that is not known', () {
    final page = read([
      ...wanted(0, '3', 'DECKHAND (EX01-002) (V.1)'),
      (160, 60, 'DECKHAND (EX01-002) (V.2)'),
      (160, 120, 'GALLEON (EX09-001)'),
    ])!;
    expect(
      [for (final row in page.rows) (row.cardId, row.version, row.copies)],
      [('EX01-002', 1, 3), ('EX01-002', 2, 0), (null, null, 0)],
    );
  });

  test('is not sure of what only one reading says, or of a tie', () {
    final page = read(
      ordered(80, '2', 'DECKHAND (EX01-002)', '#002 EX01', '1,00 6'),
      only: {
        0: const [(10, 0, 'CONTENTS'), (200, 0, '3 ARTICLES')],
        1: const [(10, 0, 'CONTENTS'), (200, 0, '8 ARTICLES')],
      },
    )!;
    expect((page.isStart, page.statedCopies), (true, null));
    final row = read(
      const [(100, 0, '3')],
      only: {
        0: const [(160, 0, 'DECKHAND (EX01-002) (V.2)')],
        1: const [(160, 0, 'DECKHAND (EX01-002)')],
      },
    )!.rows.single;
    expect(row.version, 2);
    expect(row.doubts, {MarketDoubt.version});
  });

  test('reads a long picture to its end, and each line once', () {
    final numbers = MarketReader(const [(id: 'TEST-001', name: 'Tests')]);
    final picture = Drawing(420, 3200);
    // Also where the parts of it meet, in each size.
    final tops = [for (var top = 40; top < 3150; top += 47) top];
    for (final top in tops) {
      picture
        ..write('4', 20, top, 15)
        ..write('TEST (TEST-001)', 80, top, 15);
    }
    final rows = numbers.read(picture.raster)!.rows;
    expect(rows, hasLength(tops.length));
    expect(rows.every((row) => row.copies == 4), isTrue);
  });

  test('loses no want when none of the cards is known', () {
    final page = read([
      (0, 0, '2 WANTS'),
      ...wanted(60, '3', 'GALLEON (EX09-001)'),
      (160, 120, 'SCHOONER (EX09-002)'),
    ])!;
    expect([for (final row in page.rows) row.copies], [3, 0]);
    expect(page.rows.every((row) => row.area != null), isTrue);
  });
}
