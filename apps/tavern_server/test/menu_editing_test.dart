import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:relic/relic.dart' hide Result, SameSite;
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';

const _password = 'kava ob petih';

LocalizedText _en(String text) => LocalizedText({'en': text});

SaveMenuItemRequest _item({
  String? id,
  String category = 'drinks',
  String name = 'Stout',
  LocalizedText? description,
  int price = 420,
  String currency = 'EUR',
  Set<Allergen> allergens = const {},
}) => SaveMenuItemRequest(
  id: id,
  categoryId: category,
  name: _en(name),
  description: description,
  price: Money(minorUnits: price, currencyCode: currency),
  allergens: allergens,
);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late TavernDatabase database;
  late Browser guest;
  late Browser boss;
  late Browser waiter;
  setUp(() async {
    database = (await TavernDatabase.open(
      {'DATABASE_URL': postgres.url(await postgres.createDatabase())},
      defaultMigrations: Directory('migrations'),
      defaultAuthMigrations: Directory('../../packages/realm_auth/migrations'),
    ))!;
    await database.menu.replace(readMenuFile(File('example/menu.json')));
    final app = createTavernServerApp(
      menu: database.menu,
      staff: database.staff,
      menuEditing: database.menuEditing,
    );
    final server = await app.serve(
      address: InternetAddress.loopbackIPv4,
      port: 0,
    );
    addTearDown(() async {
      await app.close();
      await database.close();
    });
    Browser open() {
      final browser = Browser(server.port);
      addTearDown(browser.close);
      return browser;
    }

    guest = open();
    boss = open();
    waiter = open();
    await boss.call(
      completeSetup,
      CompleteSetupRequest(
        token: (await database.auth.newSetupToken())!,
        email: 'boss@example.com',
        password: _password,
      ),
    );
    await boss.call(
      confirmPassword,
      const ConfirmPasswordRequest(password: _password),
    );
    final invite = await boss.call(
      addStaff,
      const AddStaffRequest(
        displayName: 'Ana',
        email: 'ana@example.com',
        role: .member,
      ),
    );
    await waiter.call(
      acceptInvite,
      AcceptInviteRequest(
        token: invite.valueOrNull!.token,
        password: _password,
      ),
    );
  });

  Future<MenuDto> menu() async =>
      (await guest.call(getMenu, const EmptyPayload())).valueOrNull!;
  Future<List<MenuItemDto>> items(String category) async =>
      (await menu()).categories.firstWhere((c) => c.id == category).items;
  Future<List<String>> ids(String category) async => [
    for (final item in await items(category)) item.id,
  ];
  void expectOk(ApiResult<Object?> result) =>
      expect(result.errorOrNull, isNull);
  void expectCode(ApiResult<Object?> result, ApiErrorCode code) =>
      expect(result.errorOrNull?.code, code);

  test(
    'only admins edit, all staff mark sold out, guests do nothing',
    () async {
      final before = await menu();
      final edits = <Future<ApiResult<EmptyPayload>> Function(Browser)>[
        (who) => who.call(saveMenuItem, _item(id: 'lager')),
        (who) => who.call(
          moveMenuItem,
          const MoveMenuEntryRequest('lager', isUp: false),
        ),
        (who) => who.call(deleteMenuItem, const MenuEntryIdRequest('lager')),
        (who) => who.call(
          saveMenuCategory,
          SaveMenuCategoryRequest(id: 'drinks', name: _en('X')),
        ),
        (who) => who.call(
          moveMenuCategory,
          const MoveMenuEntryRequest('drinks', isUp: false),
        ),
        (who) =>
            who.call(deleteMenuCategory, const MenuEntryIdRequest('drinks')),
      ];
      for (final edit in edits) {
        expectCode(await edit(guest), .unauthorized);
        expectCode(await edit(waiter), .forbidden);
      }
      const soldOut = SetAvailabilityRequest('lager', isAvailable: false);
      expectCode(
        await guest.call(setMenuItemAvailability, soldOut),
        .unauthorized,
      );
      expect(await menu(), before);

      expectOk(await waiter.call(setMenuItemAvailability, soldOut));
      expect((await items('drinks')).first.isAvailable, isFalse);
    },
  );

  test('a new item goes to the end of its category, on sale', () async {
    final before = await items('drinks');
    final request = _item(
      description: _en('Dark\nand cold'),
      allergens: const {.gluten, .milk},
    );
    expectOk(await boss.call(saveMenuItem, request));
    final after = await items('drinks');
    expect(after.take(before.length), before);
    final added = after.last;
    expect(
      added,
      MenuItemDto(
        id: added.id,
        name: request.name,
        description: request.description,
        price: request.price,
        allergens: request.allergens,
      ),
    );
  });

  test(
    'saving an item replaces all of it, but not whether it is sold out',
    () async {
      await waiter.call(
        setMenuItemAvailability,
        const SetAvailabilityRequest('lager', isAvailable: false),
      );
      final order = await ids('drinks');
      expectOk(await boss.call(saveMenuItem, _item(id: 'lager')));
      expect(await ids('drinks'), order);
      expect(
        (await items('drinks')).first,
        MenuItemDto(
          id: 'lager',
          name: _en('Stout'),
          price: Money(minorUnits: 420, currencyCode: 'EUR'),
          isAvailable: false,
        ),
      );

      expectOk(
        await boss.call(saveMenuItem, _item(id: 'lager', category: 'kitchen')),
      );
      expect(await ids('drinks'), order.skip(1));
      expect((await ids('kitchen')).last, 'lager');
    },
  );

  test('items and categories move by one place and stop at the ends', () async {
    final [first, second, ...rest] = await ids('drinks');
    final kitchen = await ids('kitchen');
    expectOk(
      await boss.call(moveMenuItem, MoveMenuEntryRequest(first, isUp: true)),
    );
    expect(await ids('drinks'), [first, second, ...rest]);
    expectOk(
      await boss.call(moveMenuItem, MoveMenuEntryRequest(first, isUp: false)),
    );
    expect(await ids('drinks'), [second, first, ...rest]);
    expect(await ids('kitchen'), kitchen);

    expectOk(
      await boss.call(
        moveMenuCategory,
        const MoveMenuEntryRequest('drinks', isUp: false),
      ),
    );
    expectOk(
      await boss.call(
        moveMenuCategory,
        const MoveMenuEntryRequest('drinks', isUp: false),
      ),
    );
    expect((await menu()).categories.map((c) => c.id), ['kitchen', 'drinks']);
  });

  test('categories are added, renamed, and deleted once empty', () async {
    expectOk(
      await boss.call(
        saveMenuCategory,
        SaveMenuCategoryRequest(id: null, name: _en('Wine')),
      ),
    );
    final wine = (await menu()).categories.last;
    expect(wine.name, _en('Wine'));
    expectOk(
      await boss.call(
        saveMenuCategory,
        SaveMenuCategoryRequest(id: wine.id, name: _en('Wines')),
      ),
    );
    expect((await menu()).categories.last.name, _en('Wines'));

    expectCode(
      await boss.call(deleteMenuCategory, const MenuEntryIdRequest('drinks')),
      .conflict,
    );
    expectOk(await boss.call(deleteMenuCategory, MenuEntryIdRequest(wine.id)));
    expect((await menu()).categories.map((c) => c.id), ['drinks', 'kitchen']);
  });

  test('the currency can change only while there is no item', () async {
    final before = await menu();
    final other = await boss.call(saveMenuItem, _item(currency: 'USD'));
    expect(other.errorOrNull?.fieldErrors, {'price': 'currency'});
    expect(await menu(), before);

    for (final category in ['drinks', 'kitchen']) {
      for (final id in await ids(category)) {
        expectOk(await boss.call(deleteMenuItem, MenuEntryIdRequest(id)));
      }
    }
    expectOk(await boss.call(saveMenuItem, _item(currency: 'USD')));
    expect((await items('drinks')).single.price.currencyCode, 'USD');
  });

  test('refuses bad input, and what is no longer there', () async {
    final before = await menu();
    for (final (request, field) in [
      (_item(name: 'a' * 121), 'name'),
      (_item(name: 'nul\u0000'), 'name'),
      (_item(description: _en('nul\u0000')), 'description'),
      (_item(name: 'half\ud800'), 'name'),
      (_item(description: _en('half\ud800')), 'description'),
      (_item(price: -1), 'price'),
      (_item(price: maxPriceMinorUnits + 1), 'price'),
    ]) {
      final result = await boss.call(saveMenuItem, request);
      expect(result.errorOrNull?.fieldErrors.keys, [field]);
    }
    final badName = await boss.call(
      saveMenuCategory,
      SaveMenuCategoryRequest(id: 'drinks', name: _en('a\nb')),
    );
    expect(badName.errorOrNull?.fieldErrors.keys, ['name']);

    for (final id in ['gone', 'nul\u0000']) {
      for (final result in [
        await waiter.call(
          setMenuItemAvailability,
          SetAvailabilityRequest(id, isAvailable: true),
        ),
        await boss.call(saveMenuItem, _item(id: id)),
        await boss.call(saveMenuItem, _item(category: id)),
        await boss.call(moveMenuItem, MoveMenuEntryRequest(id, isUp: true)),
        await boss.call(deleteMenuItem, MenuEntryIdRequest(id)),
        await boss.call(
          saveMenuCategory,
          SaveMenuCategoryRequest(id: id, name: _en('X')),
        ),
        await boss.call(moveMenuCategory, MoveMenuEntryRequest(id, isUp: true)),
        await boss.call(deleteMenuCategory, MenuEntryIdRequest(id)),
      ]) {
        expectCode(result, .notFound);
      }
    }
    expect(await menu(), before);
  });

  test('an import at the same time does not get in the way', () async {
    final example = readMenuFile(File('example/menu.json'));
    for (var i = 0; i < 10; i++) {
      final results = await Future.wait<ApiResult<Object?>>([
        database.menu
            .replace(example)
            .then((_) => const Ok<void, ApiError>(null)),
        waiter.call(
          setMenuItemAvailability,
          const SetAvailabilityRequest('lager', isAvailable: false),
        ),
        boss.call(saveMenuItem, _item(id: 'lager')),
      ]);
      results.forEach(expectOk);
    }
  });

  test('many edits at once all count', () async {
    final results = await Future.wait([
      for (var i = 0; i < 8; i++)
        boss.call(saveMenuItem, _item(name: 'Beer $i')),
      boss.call(moveMenuItem, const MoveMenuEntryRequest('lager', isUp: false)),
      waiter.call(
        setMenuItemAvailability,
        const SetAvailabilityRequest('lager', isAvailable: false),
      ),
    ]);
    results.forEach(expectOk);
    final names = {
      for (final item in await items('drinks')) item.name.resolve('en'),
    };
    expect(names, containsAll([for (var i = 0; i < 8; i++) 'Beer $i']));
  });
}
