import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

const _none = EmptyPayload();
const _oat = StockOptionUseDto(optionId: 'oat', amount: 200);
const _latteOat = StockOptionUseDto(optionId: 'latte-oat', amount: 300);

Money _eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

LocalizedText _en(String text) => LocalizedText({'en': text});

MenuOptionDto _option(String id) =>
    MenuOptionDto(id: id, name: _en(id), price: _eur(50));

/// A coffee needs milk, and can have up to two extras.
final _menu = MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'drinks',
      name: _en('Drinks'),
      items: [
        MenuItemDto(
          id: 'coffee',
          name: _en('Coffee'),
          price: _eur(200),
          optionGroupIds: const ['milk', 'extras'],
        ),
      ],
    ),
  ],
  optionGroups: [
    OptionGroupDto(
      id: 'milk',
      name: _en('Milk'),
      min: 1,
      max: 1,
      options: [_option('cow'), _option('oat'), _option('latte-oat')],
    ),
    OptionGroupDto(
      id: 'extras',
      name: _en('Extras'),
      min: 0,
      max: 2,
      options: [_option('shot'), _option('syrup')],
    ),
  ],
);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late TableCode code;
  setUp(() async {
    venue = await openVenue(postgres);
    await venue.database.menu.replace(_menu);
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '1', zone: null),
    );
    final tables = await venue.boss.call(getTables, _none);
    code = tables.valueOrNull!.tables.single.code;
  });

  Future<StockItemDto> stock(String name) async => (await venue.waiter.call(
    getStock,
    _none,
  )).valueOrNull!.items.singleWhere((item) => item.name == name);

  Future<ApiResult<void>> save(
    String name, {
    String? id,
    int? containerMl,
    List<StockUseDto> uses = const [],
    List<StockOptionUseDto>? optionUses,
  }) => venue.boss.call(
    saveStockItem,
    SaveStockItemRequest(
      id: id,
      name: name,
      containerMl: containerMl,
      lowAt: 1,
      uses: uses,
      optionUses: optionUses,
    ),
  );

  Future<ApiResult<void>> count(String id, int inStock, [int openMl = 0]) =>
      venue.waiter.call(
        countStock,
        CountStockRequest(id, StockLevel(inStock: inStock, openMl: openMl)),
      );

  /// Pieces that the option with [optionId] takes one of.
  Future<String> addFor(String optionId, int inStock) async {
    await save(
      optionId,
      optionUses: [StockOptionUseDto(optionId: optionId, amount: 1)],
    );
    final id = (await stock(optionId)).id;
    await count(id, inStock);
    return id;
  }

  Future<ApiResult<OrderDto>> order(List<(int, Set<String>)> coffees) =>
      venue.guest.call(
        placeOrder,
        PlaceOrderRequest(
          tableCode: code,
          token: .random(),
          items: [
            for (final (quantity, options) in coffees)
              OrderItemRequest(
                itemId: 'coffee',
                quantity: quantity,
                optionIds: options,
              ),
          ],
          note: null,
          expectedTotal: _eur(
            coffees.fold(0, (sum, line) {
              final (quantity, options) = line;
              return sum + quantity * (200 + 50 * options.length);
            }),
          ),
        ),
      );

  Future<bool> isAvailable(String optionId) async =>
      (await venue.guest.call(getMenu, _none)).valueOrNull!.optionGroups
          .expand((group) => group.options)
          .singleWhere((option) => option.id == optionId)
          .isAvailable;

  Future<void> setAvailable(String optionId, {required bool value}) =>
      venue.waiter.call(
        setMenuOptionAvailability,
        SetAvailabilityRequest(optionId, isAvailable: value),
      );

  test('an option takes on top of its item, and gives it back', () async {
    await save(
      'Milk',
      containerMl: 1000,
      uses: const [StockUseDto(itemId: 'coffee', amount: 10)],
      optionUses: const [_oat, _latteOat],
    );
    await count((await stock('Milk')).id, 2, 5000);
    await addFor('shot', 9);
    final placed = await order([
      (2, const {'oat', 'shot'}),
      (1, const {'latte-oat', 'shot', 'syrup'}),
      (3, const {'cow'}),
    ]);
    // Six coffees, two with oat milk, and one with more of it.
    expect((await stock('Milk')).level.openMl, 5000 - 6 * 10 - 2 * 200 - 300);
    expect((await stock('shot')).level.inStock, 6);

    await venue.waiter.call(
      setOrderStatus,
      SetOrderStatusRequest(placed.valueOrNull!.id, status: .cancelled),
    );
    expect(
      (await stock('Milk')).level,
      const StockLevel(inStock: 2, openMl: 5000),
    );
    expect((await stock('shot')).level.inStock, 9);
  });

  test('an option that runs out is sold out until there is more', () async {
    final id = await addFor('shot', 2);
    await order([
      (2, const {'cow', 'shot'}),
    ]);
    expect(await isAvailable('shot'), isFalse);
    final refused = await order([
      (1, const {'cow', 'shot'}),
    ]);
    expect(refused.errorOrNull?.code, ApiErrorCode.conflict);
    expect(
      (await order([
        (1, const {'cow'}),
      ])).isOk,
      isTrue,
    );
    await venue.waiter.call(receiveStock, ReceiveStockRequest(id, count: 5));
    expect(await isAvailable('shot'), isTrue);

    // Also when nothing needs it any more, or nobody counts it.
    await count(id, 0);
    expect(await isAvailable('shot'), isFalse);
    await save('shot', id: id, optionUses: const []);
    expect(await isAvailable('shot'), isTrue);
    final other = await addFor('syrup', 1);
    await count(other, 0);
    expect(await isAvailable('syrup'), isFalse);
    await venue.boss.call(deleteStockItem, StockIdRequest(other));
    expect(await isAvailable('syrup'), isTrue);
  });

  test('staff can overrule the stock', () async {
    final id = await addFor('shot', 1);
    await count(id, 0);
    await setAvailable('shot', value: true);
    await count(id, 0);
    expect(await isAvailable('shot'), isTrue);
    await setAvailable('shot', value: false);
    await count(id, 5);
    expect(await isAvailable('shot'), isFalse);
  });

  test('says what uses it, in the order of the menu', () async {
    const uses = [StockUseDto(itemId: 'coffee', amount: 10)];
    await save(
      'Milk',
      containerMl: 1000,
      uses: uses,
      optionUses: const [_latteOat, _oat],
    );
    final StockItemDto(:id, :optionUses) = await stock('Milk');
    expect(optionUses, [_oat, _latteOat]);

    // An app that does not know about options leaves them alone.
    await save('Milk', id: id, containerMl: 1000);
    var saved = await stock('Milk');
    expect(saved.uses, isEmpty);
    expect(saved.optionUses, [_oat, _latteOat]);

    const less = StockOptionUseDto(optionId: 'oat', amount: 150);
    await save('Milk', id: id, containerMl: 1000, optionUses: const [less]);
    saved = await stock('Milk');
    expect(saved.optionUses, [less]);

    for (final optionId in ['gone', 'coffee', 'nul\u0000']) {
      final result = await save(
        'Milk',
        id: id,
        containerMl: 1000,
        optionUses: [StockOptionUseDto(optionId: optionId, amount: 1)],
      );
      expect(result.errorOrNull?.code, ApiErrorCode.notFound, reason: optionId);
    }
    for (final optionUses in [
      const [_oat, less],
      const [StockOptionUseDto(optionId: 'oat', amount: 0)],
    ]) {
      final result = await save(
        'Milk',
        id: id,
        containerMl: 1000,
        optionUses: optionUses,
      );
      expect(result.errorOrNull?.fieldErrors, {'uses': 'invalid'});
    }
    expect(await stock('Milk'), saved);
  });

  test('editing or importing the menu keeps the uses', () async {
    final id = await addFor('shot', 1);
    await count(id, 0);
    SaveMenuOption option(String id) => SaveMenuOption(
      id: id,
      name: _en('$id!'),
      price: _eur(50),
      allergens: const {},
    );
    Future<void> saveExtras(List<String> ids) => venue.boss.call(
      saveOptionGroup,
      SaveOptionGroupRequest(
        id: 'extras',
        name: _en('Extras'),
        min: 0,
        max: 1,
        options: [for (final id in ids) option(id)],
      ),
    );
    await saveExtras(['syrup', 'shot']);
    expect((await stock('shot')).optionUses, hasLength(1));
    expect(await isAvailable('shot'), isFalse);
    await count(id, 3);
    expect(await isAvailable('shot'), isTrue);

    await count(id, 0);
    await venue.database.menu.replace(_menu); // It says what is sold out.
    expect(await isAvailable('shot'), isTrue);
    expect((await stock('shot')).optionUses, hasLength(1));

    await saveExtras(['syrup']);
    expect((await stock('shot')).optionUses, isEmpty);
  });

  test('imports, orders and counts at once do not get stuck', () async {
    final id = await addFor('shot', 1);
    await Future.wait([
      for (var i = 0; i < 5; i++) ...[
        order([
          (1, const {'cow', 'shot'}),
        ]).then((result) {
          if (!result.isOk) {
            expect(result.errorOrNull?.fieldErrors, {'items': 'unavailable'});
          }
        }),
        venue.database.menu.replace(_menu),
        count(id, i.isEven ? 0 : 1).then((r) => expect(r.isOk, isTrue)),
        setAvailable('shot', value: i.isEven),
        save(
          'shot',
          id: id,
          optionUses: const [StockOptionUseDto(optionId: 'shot', amount: 1)],
        ).then((r) => expect(r.isOk, isTrue)),
      ],
    ]);
  });

  test('adding the uses of options keeps the stock that was there', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0030') < 0) {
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
    await before.close();
    final pool = openDatabase(url);
    await pool.execute('''
WITH stock AS (
  INSERT INTO stock_items (name, in_stock, low_at) VALUES ('Cups', 7, 1)
  RETURNING id
)
INSERT INTO stock_uses (stock_id, item_id, amount)
SELECT id, 'coffee', 1 FROM stock''');
    await pool.close();

    final after = await open(Directory('migrations'));
    addTearDown(after.close);
    await after.menu.replace(_menu);
    final cups = (await after.stock.load()).items.single;
    expect((cups.name, cups.level.inStock), ('Cups', 7));
    expect(cups.uses, const [StockUseDto(itemId: 'coffee', amount: 1)]);
    expect(cups.optionUses, isEmpty);
  });
}
