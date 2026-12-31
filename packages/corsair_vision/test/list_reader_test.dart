import 'package:corsair_vision/src/line_reader.dart';
import 'package:corsair_vision/src/list_reader.dart';
import 'package:corsair_vision/src/raster.dart';
import 'package:test/test.dart';

void main() {
  final reader = ListReader(const [
    (id: 'EX01-001', name: 'Example Captain'),
    (id: 'EX01-002', name: 'Deckhand'),
    (id: 'EX01-014', name: 'Harbor Watch'),
    (id: 'EX02-014', name: 'Harbor Watch'),
    (id: 'EX02-031', name: 'Broadside'),
    (id: 'EX02-032', name: 'Cannon Mark 3'),
  ]);

  /// Each entry is a row. `|` stands between columns.
  List<ListedCard> list(List<String> rows, {double certainty = 0.99}) {
    final lines = <TextLine>[
      for (final (y, row) in rows.indexed)
        for (final (x, text) in row.split('|').indexed)
          (
            text: text,
            certainty: certainty,
            area: Area(20 + x * 120, 20 + y * 30, text.length * 10, 20),
          ),
    ];
    return reader.read(lines);
  }

  Map<String, (int?, bool)> read(List<String> rows) => {
    for (final card in list(rows))
      card.cardId: (card.areCopiesSure ? card.copies : null, card.isSure),
  };

  const deck = {
    'EX01-001': (1, true),
    'EX01-002': (4, true),
    'EX02-031': (3, true),
  };

  for (final (name, rows) in const [
    ('4x in front', ['1XEX01-001', '4XEX01-002', '3XEX02-031']),
    ('X4 behind', ['EX01-001 X1', 'EX01-002 X4', 'EX02-031 X3']),
    (
      'names around it',
      [
        'DECK',
        '1 EXAMPLE CAPTAIN (EX01-001)',
        '4 DECKHAND (EX01-002)',
        '3 BROADSIDE (EX02-031)',
      ],
    ),
    (
      'columns',
      [
        '1|EX01-001|EXAMPLE CAPTAIN',
        '4|EX01-002|DECKHAND',
        '3|EX02-031|BROADSIDE',
      ],
    ),
    // 0 and O, and 1 and I, look alike.
    ('misread letters', ['1XEXO1-0O1', '4XEX0I-002', '3XEX02-O3I']),
  ]) {
    test('reads a list with $name', () => expect(read(rows), deck));
  }

  test('takes no number of a name for the number of copies', () {
    expect(
      read([
        '4X CANNON MARK 3 (EX02-032)',
        '2X DECKHAND (EX01-002)',
        '1X BROADSIDE (EX02-031)',
      ]),
      {'EX02-032': (4, true), 'EX01-002': (2, true), 'EX02-031': (1, true)},
    );
  });

  test('goes by the column in which the numbers stand', () {
    // The 6 is a scratch, or a part of the table.
    expect(
      read([
        '1|EX01-001|EXAMPLE CAPTAIN',
        '4|EX01-002|6|DECKHAND',
        '3|EX02-031|BROADSIDE',
        '2|EX02-032|CANNON MARK 3',
      ])['EX01-002'],
      (4, true),
    );
  });

  test('is not sure which card has a name that two share', () {
    final cards = read(['4X HARBOR WATCH', '4X DECKHAND', '3X BROADSIDE']);
    expect(cards['EX01-002'], (4, true));
    final (copies, isSure) = cards['EX01-014'] ?? cards['EX02-014']!;
    expect(copies, 4);
    expect(isSure, isFalse);
  });

  test('takes no other text for cards', () {
    expect(
      read(['TOURNAMENT RESULTS', '1ST PLACE 2026-10-04', '50/50']),
      <String, (int?, bool)>{},
    );
  });

  test('counts a number only for the row that it stands in', () {
    expect(read(['4|EX01-001', '|EX01-002', '3|EX02-031']), {
      'EX01-001': (4, true),
      'EX01-002': (null, true),
      'EX02-031': (3, true),
    });
  });

  test('is not sure of a sum when one part of it is missing', () {
    final rows = list(['4XEX01-001', 'EX01-002', '3XEX01-002']);
    expect(rows.last.copies, 4);
    expect(rows.last.areCopiesSure, isFalse);
  });

  test('counts a card once that its row names twice', () {
    expect(read(['4XEX01-001 (EX01-001)']), {'EX01-001': (4, true)});
    expect(read(['EX01-001 (EX01-001) X4']), {'EX01-001': (4, true)});
    int copies(List<String> rows) => list(rows).single.copies;
    expect(copies(['EX01-001 X4', 'EX01-001 (EX01-001) X2']), 6);
    expect(copies(['4XEX01-001', '2XEX01-001 (EX01-001)']), 6);
    expect(copies(['4XEX01-001', 'EX01-001 (EX01-001)']), 5);
    expect(copies(['EX01-001 (EX01-001)', '4XEX01-001']), 5);
    // Two columns may each have some of it.
    expect(read(['4XEX01-001|2XEX01-001']), {'EX01-001': (6, true)});
  });

  test('is sure of nothing in a line that it can hardly read', () {
    final card = list(['4XEX01-001'], certainty: 0.7).single;
    expect(card.cardId, 'EX01-001');
    expect(card.isSure || card.areCopiesSure, isFalse);
  });

  test('reads a number with very many digits behind it', () {
    expect(read(['EX01-001${'7' * 99}']), {'EX01-001': (null, false)});
  });
}
