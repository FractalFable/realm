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
  setUp(() async => venue = await openVenue(postgres));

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
  }) => venue.boss.call(
    saveStockItem,
    SaveStockItemRequest(
      id: id,
      name: name,
      containerMl: containerMl,
      lowAt: lowAt,
      uses: uses,
    ),
  );

  Future<String> add(
    String name, {
    int? containerMl,
    List<StockUseDto> uses = const [],
  }) async {
    expect(
      (await save(name, containerMl: containerMl, uses: uses)).isOk,
      isTrue,
    );
    return (await stock(name)).id;
  }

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

  test('changes what there is to count', () async {
    final id = await add('Keg', containerMl: 50000, uses: [_lager]);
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
        level: const StockLevel(inStock: 0),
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

  test('an import of the menu keeps the uses', () async {
    await add('Bottles', uses: [_lemonade]);
    final menu = readMenuFile(File('example/menu.json'));
    await venue.database.menu.replace(menu);
    expect(await venue.database.menu.load(), menu);
    expect((await stock('Bottles')).uses, [_lemonade]);
    await venue.boss.call(deleteMenuItem, const MenuEntryIdRequest('lemonade'));
    expect((await stock('Bottles')).uses, isEmpty);
  });

  test('only admins say what to count, and guests see nothing', () async {
    final id = await add('Bottles');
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
    ];
    for (final call in all) {
      expectError(await call(venue.guest), .unauthorized);
    }
    expect((await stock('Bottles')).lowAt, 1);
  });

  test('refuses bad input', () async {
    await add('Bottles');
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
    for (final id in ['x', '\u0000', '00000000-0000-0000-0000-000000000000']) {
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
  });
}
