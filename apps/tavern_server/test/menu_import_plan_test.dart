import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/src/menu/services/menu_import_plan.dart';
import 'package:test/test.dart';

MenuItemDto _item(
  String id,
  Map<String, String> name, {
  int price = 100,
  bool isAvailable = true,
  List<String> groups = const [],
}) => MenuItemDto(
  id: id,
  name: LocalizedText(name),
  description: LocalizedText({'en': 'About $id', 'sl': 'O $id'}),
  price: Money(minorUnits: price, currencyCode: 'EUR'),
  allergens: const {.milk},
  isAvailable: isAvailable,
  optionGroupIds: groups,
);

final _menu = MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'drinks',
      name: LocalizedText({'en': 'Drinks', 'sl': 'Pijače'}),
      items: [
        _item('lager', {'en': 'Lager', 'sl': 'Pivo'}, isAvailable: false),
        _item('latte', {'en': 'Latte'}, groups: ['size']),
        _item('cola-small', {'en': 'Cola'}),
        _item('cola-large', {'en': 'Cola'}),
      ],
    ),
    MenuCategoryDto(
      id: 'food',
      name: LocalizedText({'en': 'Food'}),
      station: .kitchen,
      items: [
        _item('pie', {'en': 'Pie'}),
      ],
    ),
    // Somebody made a second one with the same name.
    MenuCategoryDto(
      id: 'food-2',
      name: LocalizedText({'en': 'Food'}),
      items: [
        _item('soup', {'en': 'Soup'}),
      ],
    ),
  ],
  optionGroups: [
    OptionGroupDto(
      id: 'size',
      name: LocalizedText({'en': 'Size'}),
      min: 0,
      max: 1,
      options: [
        MenuOptionDto(
          id: 'big',
          name: LocalizedText({'en': 'Big'}),
          price: Money(minorUnits: 50, currencyCode: 'EUR'),
        ),
      ],
    ),
  ],
);

(MenuDto, MenuImportResult) _plan(String text, {bool isWholeMenu = false}) {
  final (:menu, :result) = planMenuImport(
    _menu,
    text,
    isWholeMenu: isWholeMenu,
  );
  expect(result.problems, isEmpty);
  return (menu!, result);
}

List<MenuImportProblem> _problems(String text) {
  final (:menu, :result) = planMenuImport(_menu, text, isWholeMenu: false);
  expect(menu, isNull);
  return result.problems;
}

List<List<String>> _ids(MenuDto menu) => [
  for (final category in menu.categories)
    [category.id, for (final item in category.items) item.id],
];

MenuItemDto _find(MenuDto menu, String id) => menu.categories
    .expand((category) => category.items)
    .firstWhere((item) => item.id == id);

const _header = 'category_en,name_en,price,allergens\n';

void main() {
  test('the menu that was downloaded changes nothing', () {
    final text = writeMenuCsv(_menu, hasDecimalComma: true);
    for (final isWholeMenu in [false, true]) {
      final (menu, result) = _plan(text, isWholeMenu: isWholeMenu);
      expect(menu, _menu);
      expect(result, const MenuImportResult());
    }
  });

  test('a file with a few items adds and changes only those', () {
    final (menu, result) = _plan(
      '${_header}drinks,LATTE,3.50,"milk, nuts"\n'
      'Drinks,Tea,2,none\n'
      'Desserts,Cake,4,eggs\n',
    );
    expect(
      result,
      const MenuImportResult(added: 2, changed: 1, hasChanges: true),
    );
    final latte = _find(menu, 'latte');
    expect(latte.price.minorUnits, 350);
    expect(latte.allergens, {Allergen.milk, Allergen.nuts});
    // The file says nothing about these.
    expect(latte.optionGroupIds, ['size']);
    expect(latte.description, _find(_menu, 'latte').description);
    final ids = _ids(menu);
    expect(ids.first.take(5), [
      'drinks',
      'lager',
      'latte',
      'cola-small',
      'cola-large',
    ]);
    expect(ids.first, hasLength(6));
    expect(ids.sublist(1, 3), _ids(_menu).sublist(1));
    expect(menu.categories.last.name, LocalizedText({'en': 'Desserts'}));
    expect(menu.categories.last.station, PrepStation.bar);
  });

  test('a file that is the whole menu decides what stays, and the order', () {
    final (menu, result) = _plan(
      '${_header}Food,Pie,1,milk\nDrinks,Latte,1,milk\nDrinks,Lager,1,milk\n',
      isWholeMenu: true,
    );
    expect(_ids(menu), [
      ['food', 'pie'],
      ['drinks', 'latte', 'lager'],
    ]);
    expect(result.added, 0);
    expect(result.changed, 0);
    expect(result.removed, [
      LocalizedText({'en': 'Cola'}),
      LocalizedText({'en': 'Cola'}),
      LocalizedText({'en': 'Soup'}),
    ]);
    expect(result.removedCategories, [
      LocalizedText({'en': 'Food'}),
    ]);
    expect(result.changedCategories, 0);
    expect(result.hasChanges, isTrue);
    expect(_find(menu, 'lager').isAvailable, isFalse);
    expect(menu.optionGroups, _menu.optionGroups);
  });

  test('an id renames an item, and moves it to another category', () {
    const text =
        'id,category_en,station,name_en,name_sl,description_en,price,'
        'allergens\n'
        'lager,Beer,bar,House lager,,,2,gluten\n';
    final (menu, result) = _plan(text);
    expect(result, const MenuImportResult(changed: 1, hasChanges: true));
    expect(menu.categories.first.items.map((item) => item.id), [
      'latte',
      'cola-small',
      'cola-large',
    ]);
    final lager = menu.categories.last.items.single;
    expect(lager.id, 'lager');
    // An empty cell takes a text away, and one without a column stays.
    expect(lager.name, LocalizedText({'en': 'House lager'}));
    expect(lager.description, LocalizedText({'sl': 'O lager'}));
    expect(lager.isAvailable, isFalse);
  });

  test('an id that is not on the menu counts for nothing', () {
    const header = 'id,$_header';
    final (menu, result) = _plan('${header}gone,Drinks,Latte,9,none\n');
    expect(result.changed, 1);
    expect(_find(menu, 'latte').price.minorUnits, 900);
  });

  test('one row can say what counts for the whole category', () {
    const header = 'category_en,category_sl,station,name_en,price,allergens\n';
    final (menu, result) = _plan(
      '${header}Drinks,,,Tea,1,none\nDrinks,Napitki,kitchen,Milk,1,milk\n',
    );
    expect(
      menu.categories.first.name,
      LocalizedText({'en': 'Drinks', 'sl': 'Napitki'}),
    );
    expect(menu.categories.first.station, PrepStation.kitchen);
    expect(result.changedCategories, 1);
    expect(
      _problems(
        '${header}Drinks,Pijače,bar,Tea,1,none\n'
        'Drinks,Napitki,kitchen,Milk,1,milk\n',
      ),
      const [
        MenuImportProblem(.conflict, row: 3, column: 'category_sl'),
        MenuImportProblem(.conflict, row: 3, column: 'station'),
      ],
    );
  });

  test('a new language does not hide what is on the menu', () {
    const header = 'category_de,category_en,name_de,name_en,price,allergens\n';
    for (final (first, id) in [('', ''), ('id,', 'latte,')]) {
      final (menu, result) = _plan(
        '$first$header${id}Getränke,Drinks,Milchkaffee,Latte,2,milk\n',
      );
      expect(
        result,
        const MenuImportResult(
          changed: 1,
          changedCategories: 1,
          hasChanges: true,
        ),
      );
      expect(_ids(menu), _ids(_menu));
      expect(
        _find(menu, 'latte').name,
        LocalizedText({'de': 'Milchkaffee', 'en': 'Latte'}),
      );
      expect(menu.categories.first.name.resolve('de'), 'Getränke');
      expect(menu.categories.first.name.resolve('sl'), 'Pijače');
    }
  });

  test('the basis notices edits, but not what is sold out', () {
    MenuDto withFirst(MenuItemDto Function(MenuItemDto item) change) {
      final [first, ...others] = _menu.categories;
      final [item, ...items] = first.items;
      return _menu.copyWith(
        categories: [
          first.copyWith(items: [change(item), ...items]),
          ...others,
        ],
      );
    }

    final basis = basisOf(_menu);
    expect(
      basisOf(withFirst((item) => item.copyWith(isAvailable: true))),
      basis,
    );
    expect(
      basisOf(
        withFirst(
          (item) =>
              item.copyWith(price: Money(minorUnits: 101, currencyCode: 'EUR')),
        ),
      ),
      isNot(basis),
    );
  });

  test('two rows about the same item are refused', () {
    const twice = [MenuImportProblem(.duplicate, row: 3, column: 'name_en')];
    expect(
      _problems('${_header}Drinks,Latte,1,milk\nDrinks,latte,2,milk\n'),
      twice,
    );
    expect(
      _problems('${_header}Drinks,Tea,1,none\nDrinks,TEA,2,none\n'),
      twice,
    );
    expect(
      _problems('id,${_header}pie,Food,Pie,1,milk\npie,Food,Tart,1,milk\n'),
      const [MenuImportProblem(.duplicate, row: 3, column: 'id')],
    );
    // The same name in another category is another item.
    _plan('${_header}Food,Latte,1,milk\nDrinks,Latte,2,milk\n');
  });

  test('a name that two items have needs an id', () {
    expect(_problems('${_header}Drinks,Cola,1,none\n'), const [
      MenuImportProblem(.ambiguous, row: 2, column: 'name_en'),
    ]);
    final (menu, _) = _plan('id,${_header}cola-large,Drinks,Cola,3,none\n');
    expect(_find(menu, 'cola-large').price.minorUnits, 300);
    expect(_find(menu, 'cola-small').price.minorUnits, 100);
  });

  test('what is wrong with the file itself is passed on', () {
    expect(_problems('${_header}Drinks,Tea,free,none\n'), const [
      MenuImportProblem(.invalid, row: 2, column: 'price'),
    ]);
  });
}
