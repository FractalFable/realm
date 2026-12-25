import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

const _header = 'category_en,name_en,price,allergens';

List<MenuCsvRow> _rows(String text, {String? currency = 'EUR'}) {
  final (:rows, :problems) = readMenuCsv(text, menuCurrency: currency);
  expect(problems, isEmpty);
  return rows;
}

List<MenuImportProblem> _problems(String text, {String? currency = 'EUR'}) {
  final (:rows, :problems) = readMenuCsv(text, menuCurrency: currency);
  expect(rows, isEmpty);
  return problems;
}

/// The prices in [cells], or the problems with them.
Object _prices(List<String> cells, {String currency = 'EUR'}) {
  final (:rows, :problems) = readMenuCsv(
    'category_en;name_en;price;allergens\n'
    '${[for (final cell in cells) 'A;B;$cell;none\n'].join()}',
    menuCurrency: currency,
  );
  return problems.isEmpty
      ? [for (final row in rows) row.price.minorUnits]
      : problems;
}

final _menu = MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'drinks',
      name: LocalizedText({'en': 'Drinks', 'sl': 'Pijače'}),
      items: [
        MenuItemDto(
          id: 'lager',
          name: LocalizedText({'en': 'Lager; "house", 0,5 l', 'sl': 'Pivo'}),
          description: LocalizedText({'en': 'Cold\nand light'}),
          price: Money(minorUnits: 380, currencyCode: 'EUR'),
          allergens: const {.milk, .gluten},
        ),
        MenuItemDto(
          id: 'water',
          name: LocalizedText({'sl': 'Voda', 'pt-BR': 'Água'}),
          price: Money(minorUnits: 0, currencyCode: 'EUR'),
        ),
      ],
    ),
    MenuCategoryDto(
      id: 'food',
      name: LocalizedText({'en': 'Food'}),
      station: .kitchen,
      items: [
        MenuItemDto(
          id: 'pie',
          name: LocalizedText({'en': 'Pie'}),
          price: Money(minorUnits: 1205, currencyCode: 'EUR'),
          allergens: {...Allergen.values},
        ),
      ],
    ),
  ],
);

void main() {
  for (final hasDecimalComma in [false, true]) {
    test('a written menu can be read again (comma: $hasDecimalComma)', () {
      final text = writeMenuCsv(_menu, hasDecimalComma: hasDecimalComma);
      final rows = _rows(text, currency: null);
      Map<String, String> filled(Map<String, String> texts) =>
          {...texts}..removeWhere((_, text) => text.isEmpty);
      final items = [
        for (final category in _menu.categories)
          for (final item in category.items) (category, item),
      ];
      expect(rows, hasLength(items.length));
      for (final (index, (category, item)) in items.indexed) {
        final row = rows[index];
        expect(row.id, item.id);
        expect(row.station, category.station);
        expect(row.price, item.price);
        expect(row.allergens, item.allergens);
        expect(filled(row.category), category.name.translations);
        expect(filled(row.name), item.name.translations);
        expect(
          filled(row.description),
          item.description?.translations ?? isEmpty,
        );
      }
    });
  }

  test('an empty menu is written as a header', () {
    final text = writeMenuCsv(
      MenuDto(categories: const []),
      hasDecimalComma: false,
      languages: {'en'},
    );
    expect(
      text,
      '\ufeffid,category_en,station,name_en,description_en,price,currency,'
      'allergens\r\n',
    );
    expect(_problems(text), const [MenuImportProblem(.noRows)]);
  });

  test('columns can be in any order, and rows can be empty or short', () {
    final rows = _rows(
      ' Allergens ;PRICE;name_EN;category_en;name_pt-br;description_en;;\r\n'
      'Mleko, gluten;3,8;Latte;Coffee;;;;\r\n'
      ';;;;;;;\r\n'
      '\r\n'
      'none;2;Espresso;Coffee',
    );
    expect([for (final row in rows) row.number], [2, 5]);
    expect(rows.first.name, {'en': 'Latte', 'pt-BR': ''});
    expect(rows.first.allergens, {Allergen.milk, Allergen.gluten});
    expect(rows.first.id, isNull);
    expect(rows.first.station, isNull);
    expect(rows.last.price.minorUnits, 200);
    expect(rows.last.description, {'en': ''});
  });

  test('prices are read the way spreadsheets write them', () {
    expect(_prices(['3.80', '3,8', '3', '3,80 €', '€3.80', 'EUR 3.80', '0']), [
      380,
      380,
      300,
      380,
      380,
      380,
      0,
    ]);
    expect(_prices(['380'], currency: 'JPY'), [380]);
    expect(_prices(['3.80', '1.200', '-3', r'$3', '3 80', 'free', '']), const [
      MenuImportProblem(.invalid, row: 3, column: 'price'),
      MenuImportProblem(.invalid, row: 4, column: 'price'),
      MenuImportProblem(.invalid, row: 5, column: 'price'),
      MenuImportProblem(.invalid, row: 6, column: 'price'),
      MenuImportProblem(.invalid, row: 7, column: 'price'),
      MenuImportProblem(.empty, row: 8, column: 'price'),
    ]);
  });

  test('the currency comes from the menu, or else from the file', () {
    const text = '$_header,currency\nA,B,1,none,gbp\nA,C,2,none,\n';
    expect(_rows(text, currency: null).last.price.currencyCode, 'GBP');
    expect(_problems(text), const [
      MenuImportProblem(.otherCurrency, row: 2, column: 'currency'),
    ]);
    expect(
      _problems('$_header,currency\nA,B,1,none,XXX\n', currency: null),
      const [MenuImportProblem(.invalid, row: 2, column: 'currency')],
    );
    expect(_problems('$_header\nA,B,1,none\n', currency: null), const [
      MenuImportProblem(.empty, row: 2, column: 'currency'),
    ]);
  });

  test('every mistake in a row is named', () {
    expect(
      _problems(
        '$_header,station,description_en\n'
        ',,x,,garden,ok\n'
        'A,"two\nlines",1,"milk, sugar",bar,\n'
        'A,B,1,"none, milk",,"two\nlines"\n',
      ),
      const [
        MenuImportProblem(.empty, row: 2, column: 'category_en'),
        MenuImportProblem(.empty, row: 2, column: 'name_en'),
        MenuImportProblem(.invalid, row: 2, column: 'station'),
        MenuImportProblem(.invalid, row: 2, column: 'price'),
        MenuImportProblem(.empty, row: 2, column: 'allergens'),
        MenuImportProblem(.invalid, row: 3, column: 'name_en'),
        MenuImportProblem(.invalid, row: 3, column: 'allergens'),
        MenuImportProblem(.invalid, row: 4, column: 'allergens'),
      ],
    );
  });

  test('a decimal comma between commas is not read as another column', () {
    expect(_problems('$_header\nA,B,3,80,none\n'), const [
      MenuImportProblem(.extraCell, row: 2),
    ]);
    // The cell that is too many can be an empty one.
    expect(
      _problems(
        'category_en,name_en,allergens,price,description_en\nA,B,none,3,80,\n',
      ),
      const [MenuImportProblem(.extraCell, row: 2)],
    );
  });

  test('the header has to make sense', () {
    expect(
      _problems('category_en,name_en,Name_EN,cost,price\nA,B,C,1,2'),
      const [
        MenuImportProblem(.unknownColumn, row: 1, column: 'Name_EN'),
        MenuImportProblem(.unknownColumn, row: 1, column: 'cost'),
        MenuImportProblem(.missingColumn, column: 'allergens'),
      ],
    );
    expect(_problems(''), hasLength(4));
  });

  test('what is no table, or too long, is refused', () {
    expect(_problems('$_header\nA,"B,1,none\n'), const [
      MenuImportProblem(.unreadable),
    ]);
    final rows = 'A,B,1,none\n' * maxMenuCsvRows;
    expect(_rows('$_header\n$rows'), hasLength(maxMenuCsvRows));
    expect(_problems('$_header\n${rows}A,B,1,none\n'), const [
      MenuImportProblem(.tooManyRows),
    ]);
    expect(_problems('$_header\n${'A,B,x,none\n' * 60}'), hasLength(50));
  });

  test('a problem survives a JSON round trip', () {
    for (final problem in const [
      MenuImportProblem(.noRows),
      MenuImportProblem(.invalid, row: 3, column: 'price'),
    ]) {
      final json = jsonDecode(jsonEncode(problem)) as Map<String, Object?>;
      expect(MenuImportProblem.fromJson(json), problem);
    }
    expect(
      () => MenuImportProblem.fromJson(const {'kind': 'other'}),
      throwsArgumentError,
    );
  });

  test('a request and its answer survive a JSON round trip', () {
    final result = MenuImportResult(
      added: 1,
      changed: 2,
      removed: [
        LocalizedText({'en': 'Tea'}),
      ],
      changedCategories: 3,
      removedCategories: [
        LocalizedText({'en': 'Teas'}),
      ],
      hasChanges: true,
      problems: const [MenuImportProblem(.noRows)],
      basis: 'abc',
    );
    for (final sent in [
      result,
      result.copyWith(isDone: true),
      const MenuImportResult(),
    ]) {
      final json = jsonDecode(jsonEncode(sent)) as Map<String, Object?>;
      expect(MenuImportResult.fromJson(json), sent);
    }
    expect(result.copyWith(basis: 'other'), isNot(result));
    for (final accepted in [null, result]) {
      final sent = MenuImportRequest(
        text: 'a',
        isWholeMenu: true,
        accepted: accepted,
      );
      final json = jsonDecode(jsonEncode(sent)) as Map<String, Object?>;
      final received = MenuImportRequest.fromJson(json);
      expect(received.text, 'a');
      expect(received.isWholeMenu, isTrue);
      expect(received.accepted, accepted);
    }
    expect(
      () => MenuImportRequest.fromJson(const {'text': 'a'}),
      throwsArgumentError,
    );
  });
}
