import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'old_menu.dart';
import 'open_venue.dart';

const _none = EmptyPayload();
const _lager = StockUseDto(itemId: 'lager', amount: 500);
const _lemonade = StockUseDto(itemId: 'lemonade', amount: 1);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late TableDto table;
  setUp(() async {
    venue = await openVenue(postgres);
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '1', zone: null),
    );
    table = (await venue.boss.call(
      getTables,
      _none,
    )).valueOrNull!.tables.single;
  });

  Future<StockItemDto> stock(String name) async => (await venue.waiter.call(
    getStock,
    _none,
  )).valueOrNull!.items.singleWhere((item) => item.name == name);

  Future<ApiResult<void>> save(
    String name, {
    String? id,
    int? containerMl,
    int lowAt = 1,
    List<StockUseDto> uses = const [],
    StockOrderingDto? ordering,
  }) => venue.boss.call(
    saveStockItem,
    SaveStockItemRequest(
      id: id,
      name: name,
      containerMl: containerMl,
      lowAt: lowAt,
      uses: uses,
      ordering: ordering,
    ),
  );

  Future<ApiResult<void>> count(String id, int inStock, [int openMl = 0]) =>
      venue.waiter.call(
        countStock,
        CountStockRequest(id, StockLevel(inStock: inStock, openMl: openMl)),
      );

  /// Something new with [level] of it.
  Future<String> add(
    String name,
    StockLevel level, {
    int? containerMl,
    List<StockUseDto> uses = const [],
  }) async {
    expect(
      (await save(name, containerMl: containerMl, uses: uses)).isOk,
      isTrue,
    );
    final id = (await stock(name)).id;
    expect((await count(id, level.inStock, level.openMl)).isOk, isTrue);
    return id;
  }

  Future<Map<String, bool>> available() async => {
    for (final category in (await venue.guest.call(
      getMenu,
      _none,
    )).valueOrNull!.categories)
      for (final item in category.items) item.id: item.isAvailable,
  };

  Future<PlaceOrderRequest> request(Map<String, int> items) async {
    final menu = (await venue.guest.call(getMenu, _none)).valueOrNull!;
    final prices = {
      for (final category in menu.categories)
        for (final item in category.items) item.id: item.price.minorUnits,
    };
    return PlaceOrderRequest(
      tableCode: table.code,
      token: .random(),
      items: [
        for (final MapEntry(:key, :value) in items.entries)
          OrderItemRequest(itemId: key, quantity: value),
      ],
      note: null,
      expectedTotal: Money(
        minorUnits: items.entries.fold(
          0,
          (sum, item) => sum + item.value * prices[item.key]!,
        ),
        currencyCode: 'EUR',
      ),
    );
  }

  Future<OrderDto> order(Map<String, int> items) async =>
      (await venue.guest.call(placeOrder, await request(items))).valueOrNull!;

  Future<ApiResult<void>> move(OrderDto order, OrderStatus status) => venue
      .waiter
      .call(setOrderStatus, SetOrderStatusRequest(order.id, status: status));

  void expectError(
    ApiResult<Object?> result,
    ApiErrorCode code, [
    Map<String, String>? fields,
  ]) {
    expect(result.errorOrNull?.code, code);
    if (fields != null) {
      expect(result.errorOrNull!.fieldErrors, fields);
    }
  }

  test('orders take from kegs and bottles, once each', () async {
    await add(
      'Keg',
      const StockLevel(inStock: 2, openMl: 20000),
      containerMl: 50000,
      uses: [_lager],
    );
    await add(
      'Lemonade',
      const StockLevel(inStock: 10),
      uses: [
        _lemonade,
        const StockUseDto(itemId: 'peanuts', amount: 2),
      ],
    );
    final both = await request({'lager': 3, 'lemonade': 2, 'peanuts': 1});
    // The guest's app sends it again if the answer gets lost.
    await Future.wait([
      for (var i = 0; i < 3; i++) venue.guest.call(placeOrder, both),
    ]);
    expect(
      (await stock('Keg')).level,
      const StockLevel(inStock: 2, openMl: 18500),
    );
    expect((await stock('Lemonade')).level, const StockLevel(inStock: 6));
    await order({'tomato-soup': 1}); // Nobody counts soup.
    expect((await stock('Lemonade')).level, const StockLevel(inStock: 6));
  });

  test('orders at the same time all count', () async {
    await add(
      'Keg',
      const StockLevel(inStock: 0, openMl: 50000),
      containerMl: 50000,
      uses: [_lager],
    );
    await add('Bottles', const StockLevel(inStock: 9), uses: [_lemonade]);
    final requests = [
      for (var i = 0; i < 8; i++)
        await request(
          i.isEven ? {'lager': 1, 'lemonade': 1} : {'lemonade': 1, 'lager': 1},
        ),
    ];
    final results = await Future.wait([
      for (final request in requests) venue.guest.call(placeOrder, request),
    ]);
    expect(results.every((result) => result.isOk), isTrue);
    expect((await stock('Keg')).level.openMl, 46000);
    expect((await stock('Bottles')).level.inStock, 1);
  });

  test('what runs out is sold out, until there is some again', () async {
    final id = await add(
      'Bottles',
      const StockLevel(inStock: 2),
      uses: [
        _lemonade,
        const StockUseDto(itemId: 'white-wine', amount: 1),
      ],
    );
    // Staff have marked this themselves, so it stays that way.
    await venue.waiter.call(
      setMenuItemAvailability,
      const SetAvailabilityRequest('white-wine', isAvailable: false),
    );
    // More than there is: whoever counted may have missed one.
    await order({'lemonade': 3});
    expect((await stock('Bottles')).level.inStock, -1);
    expect((await available())['lemonade'], isFalse);
    expectError(
      await venue.guest.call(placeOrder, await request({'lemonade': 1})),
      .conflict,
    );

    await venue.waiter.call(receiveStock, ReceiveStockRequest(id, count: 24));
    expect((await stock('Bottles')).level.inStock, 23);
    final menu = await available();
    expect((menu['lemonade'], menu['white-wine']), (true, false));
  });

  test('staff can overrule the stock', () async {
    final id = await add(
      'Bottles',
      const StockLevel(inStock: 1),
      uses: [_lemonade],
    );
    Future<void> set({required bool value}) => venue.waiter.call(
      setMenuItemAvailability,
      SetAvailabilityRequest('lemonade', isAvailable: value),
    );
    await count(id, 0);
    expect((await available())['lemonade'], isFalse);
    await set(value: true); // There is one more behind the bar.
    await count(id, 0);
    expect((await available())['lemonade'], isTrue);
    await set(value: false);
    await count(id, 5);
    expect((await available())['lemonade'], isFalse);
  });

  test('an item is back only when everything for it is', () async {
    final uses = [_lemonade];
    final syrup = await add('Syrup', const StockLevel(inStock: 1), uses: uses);
    final water = await add('Water', const StockLevel(inStock: 1), uses: uses);
    await count(syrup, 0);
    await count(water, 0);
    await count(syrup, 5);
    expect((await available())['lemonade'], isFalse);
    // Also if the last thing in the way is not needed any more.
    await save('Water', id: water);
    expect((await available())['lemonade'], isTrue);

    await count(syrup, 0);
    expect((await available())['lemonade'], isFalse);
    await venue.boss.call(deleteStockItem, StockIdRequest(syrup));
    expect((await available())['lemonade'], isTrue);
  });

  test('a cancelled order gives back what nobody has made', () async {
    await add('Bottles', const StockLevel(inStock: 2), uses: [_lemonade]);
    final first = await order({'lemonade': 2});
    expect((await available())['lemonade'], isFalse);
    await move(first, .accepted);
    await move(first, .cancelled);
    expectError(await move(first, .cancelled), .conflict);
    expect((await stock('Bottles')).level.inStock, 2);
    expect((await available())['lemonade'], isTrue);

    final made = await order({'lemonade': 1});
    await move(made, .ready);
    await move(made, .cancelled);
    expect((await stock('Bottles')).level.inStock, 1);

    // The bar has poured its part, and the kitchen has not started.
    final half = await order({'lemonade': 1, 'tomato-soup': 1});
    await venue.waiter.call(
      finishTicket,
      FinishTicketRequest(half.id, station: .bar),
    );
    await move(half, .cancelled);
    expect((await stock('Bottles')).level.inStock, 0);
  });

  test('a later count wins over a cancelled order', () async {
    final id = await add(
      'Keg',
      const StockLevel(inStock: 3, openMl: 5000),
      containerMl: 50000,
      uses: [_lager],
    );
    final before = await order({'lager': 2});
    await count(id, 3, 4500);
    final between = await order({'lager': 1});
    await move(before, .cancelled);
    expect((await stock('Keg')).level.openMl, 4000);
    await venue.waiter.call(
      openContainer,
      OpenContainerRequest(id, inStock: 3),
    );
    await move(between, .cancelled);
    expect(
      (await stock('Keg')).level,
      const StockLevel(inStock: 2, openMl: 50000),
    );
  });

  test('opens one keg, also if two people say so', () async {
    final id = await add(
      'Keg',
      const StockLevel(inStock: 2),
      containerMl: 30000,
    );
    final results = await Future.wait([
      for (var i = 0; i < 2; i++)
        venue.waiter.call(openContainer, OpenContainerRequest(id, inStock: 2)),
    ]);
    expect(results.where((result) => result.isOk), hasLength(1));
    expectError(results.singleWhere((result) => !result.isOk), .conflict, {
      'inStock': 'changed',
    });
    expect(
      (await stock('Keg')).level,
      const StockLevel(inStock: 1, openMl: 30000),
    );
    // One that nobody counted.
    await count(id, 0);
    final last = OpenContainerRequest(id, inStock: 0);
    expect((await venue.waiter.call(openContainer, last)).isOk, isTrue);
    expect(
      (await stock('Keg')).level,
      const StockLevel(inStock: 0, openMl: 30000),
    );
  });

  test('remembers who changed what, and by how much', () async {
    final id = await add(
      'Keg',
      const StockLevel(inStock: 2, openMl: 700),
      containerMl: 50000,
    );
    await venue.waiter.call(receiveStock, ReceiveStockRequest(id, count: 3));
    expect(
      (await stock('Keg')).level,
      const StockLevel(inStock: 5, openMl: 700),
    );
    await venue.waiter.call(
      openContainer,
      OpenContainerRequest(id, inStock: 5),
    );
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    final rows = await pool.execute('''
SELECT kind, in_stock, open_ml, display_name::text
FROM stock_changes JOIN staff_profiles USING (account_id) ORDER BY id''');
    expect(rows, [
      ['counted', 2, 700, 'Ana'],
      ['received', 3, 0, 'Ana'],
      ['opened', -1, 49300, 'Ana'],
    ]);
  });

  test('changes what there is to count, and keeps the level', () async {
    final id = await add(
      'Keg',
      const StockLevel(inStock: 2, openMl: 100),
      containerMl: 50000,
      uses: [_lager],
    );
    const small = StockUseDto(itemId: 'lager', amount: 300);
    expect(
      (await save(
        ' Lager keg ',
        id: id,
        containerMl: 30000,
        lowAt: 2,
        uses: [_lemonade, small],
      )).isOk,
      isTrue,
    );
    expect(
      await stock('Lager keg'),
      StockItemDto(
        id: id,
        name: 'Lager keg',
        containerMl: 30000,
        level: const StockLevel(inStock: 2, openMl: 100),
        lowAt: 2,
        uses: const [small, _lemonade], // As on the menu.
      ),
    );
    expectError(await save('Lager keg', id: id), .validationFailed, {
      'containerMl': 'invalid',
    });
    expectError(await save('Lager keg'), .conflict, {'name': 'taken'});

    for (final uses in [
      [_lemonade],
      <StockUseDto>[],
    ]) {
      await save('Lager keg', id: id, containerMl: 30000, uses: uses);
      expect((await stock('Lager keg')).uses, uses);
    }
    final request = StockIdRequest(id);
    expect((await venue.boss.call(deleteStockItem, request)).isOk, isTrue);
    expect(
      (await venue.waiter.call(getStock, _none)).valueOrNull!.items,
      isEmpty,
    );
    expectError(await venue.boss.call(deleteStockItem, request), .notFound);
  });

  test('remembers who delivers something, and how many to have', () async {
    const brewery = StockOrderingDto(supplier: 'Brewery', fillTo: 6);
    await save(
      'Keg',
      containerMl: 50000,
      ordering: const StockOrderingDto(supplier: ' Brewery ', fillTo: 6),
    );
    final StockItemDto(:id, :ordering) = await stock('Keg');
    expect(ordering, brewery);
    Future<StockOrderingDto> saved(StockOrderingDto? ordering) async {
      final result = await save(
        'Keg',
        id: id,
        containerMl: 50000,
        ordering: ordering,
      );
      expect(result.isOk, isTrue);
      return (await stock('Keg')).ordering;
    }

    // An app from before there were suppliers says nothing about them.
    expect(await saved(null), brewery);
    const onlySupplier = StockOrderingDto(supplier: 'Other');
    expect(await saved(onlySupplier), onlySupplier);
    expect(await saved(const StockOrderingDto()), const StockOrderingDto());
    await save('Cola');
    expect((await stock('Cola')).ordering, const StockOrderingDto());

    for (final (supplier, fillTo, field) in [
      (' ', null, 'supplier'),
      ('\u0000', null, 'supplier'),
      ('š' * 61, null, 'supplier'),
      (null, 1, 'fillTo'), // It would be low again at once.
      (null, 100001, 'fillTo'),
    ]) {
      expectError(
        await save(
          'New',
          ordering: StockOrderingDto(supplier: supplier, fillTo: fillTo),
        ),
        .validationFailed,
        {field: 'invalid'},
      );
    }
  });

  test('adding suppliers keeps what is in stock', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0046') < 0) {
        file.copySync('${old.path}/$name');
      }
    }
    Future<TavernDatabase> open(Directory migrations) async =>
        (await TavernDatabase.open(
          {'DATABASE_URL': url},
          defaultMigrations: migrations,
          defaultAuthMigrations: Directory(
            '../../packages/realm_auth/migrations',
          ),
        ))!;
    await (await open(old)).close();
    final pool = openDatabase(url);
    addTearDown(pool.close);
    await pool.execute('''
INSERT INTO stock_items (name, container_ml, in_stock, open_ml, low_at)
VALUES ('Keg', 50000, 2, 700, 1)''');
    final after = await open(Directory('migrations'));
    addTearDown(after.close);
    final keg = (await after.stock.load()).items.single;
    expect(
      (keg.name, keg.level, keg.lowAt, keg.ordering),
      (
        'Keg',
        const StockLevel(inStock: 2, openMl: 700),
        1,
        const StockOrderingDto(),
      ),
    );
  });

  test('an import of the menu keeps the uses', () async {
    final id = await add(
      'Bottles',
      const StockLevel(inStock: 1),
      uses: [_lemonade],
    );
    await count(id, 0);
    final menu = readMenuFile(File('example/menu.json'));
    await venue.database.menu.replace(menu);
    expect(await venue.database.menu.load(), menu);
    expect((await stock('Bottles')).uses, [_lemonade]);
    await venue.boss.call(deleteMenuItem, const MenuEntryIdRequest('lemonade'));
    expect((await stock('Bottles')).uses, isEmpty);
  });

  test('imports, orders and counts at once do not get stuck', () async {
    final id = await add(
      'Bottles',
      const StockLevel(inStock: 1),
      uses: [
        _lemonade,
        const StockUseDto(itemId: 'peanuts', amount: 1),
      ],
    );
    final menu = await venue.database.menu.load();
    await Future.wait([
      for (var i = 0; i < 5; i++) ...[
        venue.guest.call(placeOrder, await request({'peanuts': 1})).then((r) {
          if (!r.isOk) {
            expectError(r, .conflict, {'items': 'unavailable'});
          }
        }),
        venue.database.menu.replace(menu),
        count(id, i.isEven ? 0 : 1).then((r) => expect(r.isOk, isTrue)),
        save(
          'Bottles',
          id: id,
          uses: [if (i.isEven) _lemonade],
        ).then((r) => expect(r.isOk, isTrue)),
      ],
    ]);
  });

  test('only admins say what to count, and guests see nothing', () async {
    final id = await add('Bottles', const StockLevel(inStock: 1));
    final change = SaveStockItemRequest(
      id: id,
      name: 'Other',
      containerMl: null,
      lowAt: 0,
      uses: const [],
    );
    final forAdmins = <Future<ApiResult<Object?>> Function(Browser)>[
      (who) => who.call(saveStockItem, change),
      (who) => who.call(deleteStockItem, StockIdRequest(id)),
    ];
    for (final call in forAdmins) {
      expectError(await call(venue.waiter), .forbidden);
    }
    final all = <Future<ApiResult<Object?>> Function(Browser)>[
      ...forAdmins,
      (who) => who.call(getStock, _none),
      (who) => who.call(
        countStock,
        CountStockRequest(id, const StockLevel(inStock: 9)),
      ),
      (who) => who.call(receiveStock, ReceiveStockRequest(id, count: 1)),
      (who) => who.call(openContainer, OpenContainerRequest(id, inStock: 1)),
    ];
    for (final call in all) {
      expectError(await call(venue.guest), .unauthorized);
    }
    expect((await stock('Bottles')).level.inStock, 1);
  });

  test('refuses bad input', () async {
    final id = await add('Bottles', const StockLevel(inStock: 1));
    expectError(
      await save(' ', containerMl: 0, lowAt: -1, uses: [_lager, _lager]),
      .validationFailed,
      {
        'name': 'invalid',
        'containerMl': 'invalid',
        'lowAt': 'invalid',
        'uses': 'invalid',
      },
    );
    for (final itemId in ['gone', '\u0000']) {
      expectError(
        await save('New', uses: [StockUseDto(itemId: itemId, amount: 1)]),
        .notFound,
      );
    }
    for (final (inStock, openMl) in [(-1, 0), (100001, 0), (1, 1), (1, -1)]) {
      expectError(await count(id, inStock, openMl), .validationFailed);
    }
    for (final came in [0, -1, 100000, 100001]) {
      expectError(
        await venue.waiter.call(
          receiveStock,
          ReceiveStockRequest(id, count: came),
        ),
        .validationFailed,
      );
    }
    expectError(
      await venue.waiter.call(
        openContainer,
        OpenContainerRequest(id, inStock: 1),
      ),
      .validationFailed,
    );
    for (final id in ['x', '\u0000', '00000000-0000-0000-0000-000000000000']) {
      expectError(await count(id, 1), .notFound);
      expectError(await save('New', id: id), .notFound);
      expectError(
        await venue.boss.call(deleteStockItem, StockIdRequest(id)),
        .notFound,
      );
    }
    expect(
      (await venue.waiter.call(getStock, _none)).valueOrNull!.items,
      hasLength(1),
    );
  });

  test('adding stock keeps what was in the database', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0018') < 0) {
        file.copySync('${old.path}/$name');
      }
    }
    Future<TavernDatabase> open(Directory migrations) async =>
        (await TavernDatabase.open(
          {'DATABASE_URL': url},
          defaultMigrations: migrations,
          defaultAuthMigrations: Directory(
            '../../packages/realm_auth/migrations',
          ),
        ))!;
    final before = await open(old);
    final menu = await insertOldMenu(url);
    await before.close();
    final after = await open(Directory('migrations'));
    addTearDown(after.close);
    expect(await after.menu.load(), menu);
    expect((await after.stock.load()).items, isEmpty);
  });

  test('the database refuses bad rows', () async {
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    for (final values in [
      "' ', NULL, 0, 0",
      "'Bottles', NULL, 1, 0",
      "'Keg', 0, 0, 0",
      "'Keg', 50000, 0, -1",
    ]) {
      await expectLater(
        pool.execute(
          'INSERT INTO stock_items (name, container_ml, open_ml, low_at) '
          'VALUES ($values)',
        ),
        throwsA(anything),
        reason: values,
      );
    }
    for (final values in ["'', NULL", "'${'x' * 61}', NULL", 'NULL, 0']) {
      await expectLater(
        pool.execute(
          'INSERT INTO stock_items (name, low_at, supplier, fill_to) '
          "VALUES ('Bottles', 0, $values)",
        ),
        throwsA(anything),
        reason: values,
      );
    }
  });
}
