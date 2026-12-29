import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final base = buildDefaultCorsairCatalog();
  final cards = base.manifest.toJson();
  final catalog = CardCatalog.fromManifest(
    CardPackManifest.fromJson({
      ...cards,
      'cards': [
        for (final card in cards['cards']! as List<Object?>)
          {
            ...card! as Map<String, Object?>,
            if ((card as Map)['id'] == 'EX01-003') 'name': 'Unit 7, the "Last"',
            if (card['id'] == 'EX01-004') 'name': 'Scout MK-2',
          },
      ],
    }),
  );
  CardText read(String text, {CardLists? lists}) =>
      readCardText(text, catalog: catalog, lists: lists ?? CardLists());
  List<UnreadReason> reasons(String text) => [
    for (final line in read(text).unread) line.reason,
  ];

  test('reads the ways in which people write a card and its copies', () {
    for (final (line, copies) in [
      ('4xEX01-001', 4),
      ('4x EX01-001', 4),
      ('4 x ex01-001', 4),
      ('4 ${catalog['EX01-001']!.name} EX01-001', 4),
      ('4x ${catalog['EX01-001']!.name} (EX01-001)', 4),
      ('EX01-001 x4', 4),
      ('EX01-001: 4', 4),
      ('EX01-001,4', 4),
      ('EX01-001\t4', 4),
      ('"4";"[EX01-001]";"English"', 4),
      ('4 EX01–001', 4),
      ('4 EX01-001_p1', 4),
      ('EX01-001', 1),
      ('- EX01-001', 1),
    ]) {
      final result = read(line);
      expect(result.copies, {'EX01-001': copies}, reason: line);
      expect(result.unread, isEmpty, reason: line);
    }
  });

  test('a number in the name is not the number of copies', () {
    for (final (line, copies) in [
      ('2 Unit 7, the "Last" EX01-003', 2),
      ('EX01-003 unit 7, the last', 1),
    ]) {
      expect(read(line).copies, {'EX01-003': copies}, reason: line);
    }
  });

  test('a name that looks like a card number is no other card', () {
    expect(read('3 Scout MK-2 (EX01-004)').copies, {'EX01-004': 3});
  });

  test('never takes a count in an unknown form for one copy', () {
    for (final line in [
      'EX01-001 4pcs',
      'EX01-001 Qty=4',
      'EX01-001 *4',
      '4* EX01-001',
      'EX01-001 4.',
      '1. EX01-001 *4',
      '1 EX01-001 4pcs',
      '1 EX01-001 Qty=4',
    ]) {
      expect(read(line).copies, isEmpty, reason: line);
      expect(reasons(line), [UnreadReason.unclearCount], reason: line);
    }
    for (final line in ['4 EX01-001 EX99-001', '4xEX01-001 4xEX99-001']) {
      expect(read(line).copies, isEmpty, reason: line);
      expect(reasons(line), [UnreadReason.severalCards], reason: line);
    }
  });

  test('adds up lines of one card, and passes over what says nothing', () {
    final result = read(
      '# Mine\r\n\r\n2 EX01-001\r\n// more\r\n1 EX01-001\n0 EX01-002\n',
    );
    expect(result.copies, {'EX01-001': 3});
    expect(result.unread, isEmpty);
  });

  test('says which lines it leaves out, and why', () {
    expect(
      reasons(
        'Characters\n4 EX99-001\n1 EX01-001 EX01-002\nEX01-001 3 2024\n'
        'EX01-001 4.0\n1000 EX01-001\n${'9' * 40} EX01-001\n'
        '2x EX01-001 x3',
      ),
      [
        UnreadReason.noNumber,
        UnreadReason.unknownCard,
        UnreadReason.severalCards,
        UnreadReason.unclearCount,
        UnreadReason.unclearCount,
        UnreadReason.tooMany,
        UnreadReason.tooMany,
        UnreadReason.unclearCount,
      ],
    );
    expect(read('\n 4 EX99-001 ').unread.single, (
      number: 2,
      text: '4 EX99-001',
      reason: UnreadReason.unknownCard,
    ));
    // The first line still counts if the second one is too many.
    final sum = read('999 EX01-001\n1 EX01-001');
    expect(sum.copies, {'EX01-001': 999});
    expect(sum.unread.single.reason, UnreadReason.tooMany);
  });

  test('a table says in its first line where the copies are', () {
    final result = read(
      'Name,Number,Year,Quantity,Price\n'
      '"Lyra, Captain",EX01-001,2024,3,"1,50"\n'
      'Other,EX01-002,2024,,0.10\n'
      'Third,EX01-004,2024,0,0.10\n',
    );
    expect(result.copies, {'EX01-001': 3});
    expect(result.unread.single.reason, UnreadReason.unclearCount);
    // The set and a date look much like card numbers.
    final sets = read(
      'Quantity,Number,Name,Set,Added\n4,EX01-001,Lyra,EX-01,Jan-24',
    );
    expect(sets.copies, {'EX01-001': 4});
    expect(sets.unread, isEmpty);
    expect(read('4,EX01-001,Lyra,EX-01').copies, {'EX01-001': 4});
    expect(read('Card\tQty\nEX01-001\t2').copies, {'EX01-001': 2});
    expect(read('qty;card\n2;EX01-001').copies, {'EX01-001': 2});
  });

  test('cards on the lists are known although no pack has them', () {
    final lists = CardLists(const {'GONE-9': CardCounts(toBuy: 1)});
    expect(read('2 GONE-9', lists: lists).copies, {'GONE-9': 2});
    expect(reasons('2 GONE-9'), [UnreadReason.unknownCard]);
  });

  test('new copies come on top of the owned ones, or instead of them', () {
    final lists = CardLists(const {
      'A': CardCounts(owned: 2, wanted: 1),
      'B': CardCounts(owned: 1, toBuy: 3),
      'C': CardCounts(wanted: 1),
    });
    const copies = {'A': 1, 'D': 4};
    expect(ownedCounts(lists, copies, replaces: false), const {
      'A': CardCounts(owned: 3, wanted: 1),
      'D': CardCounts(owned: 4),
    });
    expect(ownedCounts(lists, copies, replaces: true), const {
      'A': CardCounts(owned: 1, wanted: 1),
      'B': CardCounts(toBuy: 3),
      'D': CardCounts(owned: 4),
    });
  });
}
