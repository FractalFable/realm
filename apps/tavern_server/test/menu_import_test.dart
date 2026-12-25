import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'open_venue.dart';

const _header = 'category_en,name_en,price,allergens\n';

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  setUp(() async => venue = await openVenue(postgres));

  Future<MenuDto> menu() async =>
      (await venue.guest.call(getMenu, const EmptyPayload())).valueOrNull!;

  Future<ApiResult<MenuImportResult>> send(
    String text, {
    Browser? who,
    bool isWholeMenu = false,
    MenuImportResult? accepted,
  }) => (who ?? venue.boss).call(
    importMenu,
    MenuImportRequest(text: text, isWholeMenu: isWholeMenu, accepted: accepted),
  );

  /// Looks first, as the staff app does, and then imports.
  Future<MenuImportResult> run(String text, {bool isWholeMenu = false}) async {
    final seen = (await send(text, isWholeMenu: isWholeMenu)).valueOrNull!;
    expect(seen.problems, isEmpty);
    expect(seen.isDone, isFalse);
    final result = await send(text, isWholeMenu: isWholeMenu, accepted: seen);
    expect(result.valueOrNull, seen.copyWith(isDone: true));
    return seen.copyWith(basis: '');
  }

  test('only admins can import a menu', () async {
    final before = await menu();
    const text = '${_header}Drinks,Tea,2,none\n';
    final seen = (await send(text)).valueOrNull!;
    for (final (who, code) in [
      (venue.guest, ApiErrorCode.unauthorized),
      (venue.waiter, ApiErrorCode.forbidden),
    ]) {
      final result = await send(text, who: who, accepted: seen);
      expect(result.errorOrNull?.code, code);
    }
    expect(await menu(), before);
  });

  test('looking at a file, or one with a mistake, changes nothing', () async {
    final before = await menu();
    await send('${_header}Drinks,Tea,2,none\n', isWholeMenu: true);
    const problems = [MenuImportProblem(.empty, row: 2, column: 'allergens')];
    const bad = MenuImportResult(problems: problems);
    final result = await send('${_header}Drinks,Tea,2,\n', accepted: bad);
    expect(result.valueOrNull?.copyWith(basis: ''), bad);
    expect(await menu(), before);
  });

  test('items keep their stock, options and sold-out marks', () async {
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    await pool.execute('''
WITH s AS (INSERT INTO stock_items (name, low_at) VALUES ('Keg', 0) RETURNING id)
INSERT INTO stock_uses (stock_id, item_id, amount, made_sold_out)
SELECT id, 'white-wine', 1, true FROM s''');
    Future<Object?> uses() async => (await pool.execute(
      'SELECT item_id::text, made_sold_out FROM stock_uses',
    )).single.toList();
    final before = await menu();

    final result = await run(
      '${_header}Drinks,White wine,9.10,sulphites\nDrinks,Tea,2,none\n',
    );
    expect(result.added, 1);
    expect(result.changed, 1);

    final drinks = (await menu()).categories.first.items;
    final wine = drinks.firstWhere((item) => item.id == 'white-wine');
    final old = before.categories.first.items.firstWhere(
      (item) => item.id == 'white-wine',
    );
    expect(
      wine,
      old.copyWith(price: Money(minorUnits: 910, currencyCode: 'EUR')),
    );
    expect(drinks.last.name, LocalizedText({'en': 'Tea'}));
    expect(await uses(), ['white-wine', true]);
    expect((await menu()).optionGroups, before.optionGroups);
  });

  test('the whole menu can go out and come back in another order', () async {
    final before = await menu();
    final text = writeMenuCsv(before, hasDecimalComma: true);
    expect(await run(text, isWholeMenu: true), const MenuImportResult());
    expect(await menu(), before);

    final [header, ...rows, _] = text.split('\r\n');
    final turned = [header, ...rows.reversed].join('\r\n');
    final result = await run(turned, isWholeMenu: true);
    expect(result, const MenuImportResult(hasChanges: true));
    expect(
      [for (final category in (await menu()).categories) category.id],
      [for (final category in before.categories.reversed) category.id],
    );

    final last = await run(
      '${_header}New,Only this,1,none\n',
      isWholeMenu: true,
    );
    expect(
      last.removed,
      hasLength(before.categories.expand((c) => c.items).length),
    );
    expect((await menu()).categories.single.items, hasLength(1));
  });

  test('nothing happens that the admin has not seen', () async {
    const text = '${_header}Drinks,Tea,2,none\n';
    final seen = (await send(text, isWholeMenu: true)).valueOrNull!;
    // Meanwhile, somebody else changes something that is not in the summary.
    await venue.boss.call(
      saveMenuItem,
      SaveMenuItemRequest(
        id: 'lager',
        categoryId: 'drinks',
        name: LocalizedText({'en': 'Stout'}),
        description: null,
        price: Money(minorUnits: 100, currencyCode: 'EUR'),
        allergens: const {},
      ),
    );
    final before = await menu();
    final result = (await send(
      text,
      isWholeMenu: true,
      accepted: seen,
    )).valueOrNull!;
    expect(result.isDone, isFalse);
    expect(result.basis, isNot(seen.basis));
    expect(await menu(), before);
  });

  test('a full file fits, also on an empty menu', () async {
    await venue.database.menu.replace(MenuDto(categories: const []));
    final text = [
      'category_en,name_en,description_en,price,currency,allergens',
      for (var i = 0; i < maxMenuCsvRows; i++)
        'Category ${i % 20},Item $i,${'Nice. ' * 20},1.50,GBP,none',
    ].join('\n');
    expect((await run(text)).added, maxMenuCsvRows);
    final now = await menu();
    expect(now.currencyCode, 'GBP');
    expect(now.categories, hasLength(20));
    expect(now.categories.first.items[1].name.resolve('en'), 'Item 20');
  });
}
