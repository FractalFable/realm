import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_tables/src/print/table_cards.dart';

import 'sample_tables.dart';

void main() {
  test('has a card per table, and escapes every text', () {
    final page = tableCardsPage(
      [
        sampleTable('1', zone: '<img src=x onerror=alert(1)>'),
        sampleTable('2').copyWith(name: '<b>2'),
      ],
      venueName: '</title><script>Example & Sons',
      link: (table) => Uri.parse('https://example.com/t/${table.code.value}'),
    );
    expect('<section>'.allMatches(page), hasLength(2));
    expect('<svg'.allMatches(page), hasLength(2));
    expect(page, isNot(contains('<script')));
    expect(page, isNot(contains('<img')));
    expect(page, isNot(contains('<b>')));
    expect(page, contains('Example &amp; Sons'));
  });
}
