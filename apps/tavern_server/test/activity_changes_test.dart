import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

const _none = EmptyPayload();

Money _eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');
LocalizedText _en(String text) => LocalizedText({'en': text});

/// What the activity log says about changes that no other table remembers.
void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  setUp(() async => venue = await openVenue(postgres));

  Future<List<ActivityDto>> log(ActivityGroup group) async =>
      (await venue.boss.call(
        getActivityLog,
        ActivityLogRequest(group: group),
      )).valueOrNull!.entries;
  Future<MenuDto> menu() async =>
      (await venue.guest.call(getMenu, _none)).valueOrNull!;
  Future<void> boss<T>(Endpoint<T, EmptyPayload> endpoint, T body) async =>
      expect((await venue.boss.call(endpoint, body)).errorOrNull, isNull);

  /// The entries of [group] since [before], the oldest first.
  Future<List<(ActivityKind, String?, ActivityChangeDto?)>> since(
    List<ActivityDto> before,
    ActivityGroup group,
  ) async {
    final now = await log(group);
    return [
      for (final entry
          in now.take(now.length - before.length).toList().reversed)
        (entry.kind, entry.by, entry.change),
    ];
  }

  const admin = 'boss@example.com';

  test('items: what is new, different, or gone', () async {
    final [drinks, food, ...] = (await menu()).categories;
    SaveMenuItemRequest tea({
      String? id,
      String name = 'Tea',
      int price = 200,
      String? description,
      Set<Allergen> allergens = const {},
      String? categoryId,
      List<String>? groups,
    }) => SaveMenuItemRequest(
      id: id,
      categoryId: categoryId ?? drinks.id,
      name: _en(name),
      description: description == null ? null : _en(description),
      price: _eur(price),
      allergens: allergens,
      optionGroupIds: groups,
    );
    await boss(saveMenuItem, tea());
    final id = (await menu()).categories.first.items.last.id;
    await boss(saveMenuItem, tea(id: id)); // As it was, so nothing is noted.
    await boss(moveMenuItem, MoveMenuEntryRequest(id, isUp: true));
    await boss(saveMenuItem, tea(id: id, price: 250));
    await boss(
      saveMenuItem,
      tea(
        id: id,
        name: 'Green tea',
        price: 250,
        description: 'Hot',
        allergens: {.milk, .nuts},
        categoryId: food.id,
      ),
    );
    await boss(deleteMenuItem, MenuEntryIdRequest(id));
    expect(await since(const [], .menu), [
      (
        ActivityKind.menuItemAdded,
        admin,
        ActivityChangeDto(item: _en('Tea'), price: _eur(200)),
      ),
      (
        ActivityKind.menuItemChanged,
        admin,
        ActivityChangeDto(
          item: _en('Tea'),
          price: _eur(250),
          oldPrice: _eur(200),
          parts: const {.price},
        ),
      ),
      (
        ActivityKind.menuItemChanged,
        admin,
        ActivityChangeDto(
          item: _en('Green tea'),
          oldItem: _en('Tea'),
          parts: const {.name, .description, .category, .allergens},
        ),
      ),
      (
        ActivityKind.menuItemDeleted,
        admin,
        ActivityChangeDto(item: _en('Green tea')),
      ),
    ]);
  });

  test('categories and choices', () async {
    await boss(
      saveMenuCategory,
      SaveMenuCategoryRequest(id: null, name: _en('Snacks')),
    );
    final id = (await menu()).categories.last.id;
    for (final station in [PrepStation.kitchen, null]) {
      await boss(
        saveMenuCategory,
        SaveMenuCategoryRequest(id: id, name: _en('Snacks'), station: station),
      );
    }
    await boss(deleteMenuCategory, MenuEntryIdRequest(id));

    SaveOptionGroupRequest milk({
      String? id,
      int max = 1,
      List<SaveMenuOption>? options,
    }) => SaveOptionGroupRequest(
      id: id,
      name: _en('Milk'),
      min: 0,
      max: max,
      options:
          options ??
          [
            for (final name in ['Oat', 'Soy'])
              SaveMenuOption(
                id: null,
                name: _en(name),
                price: _eur(50),
                allergens: const {},
              ),
          ],
    );
    await boss(saveOptionGroup, milk());
    final group = (await menu()).optionGroups.last;
    final same = [
      for (final option in group.options)
        SaveMenuOption(
          id: option.id,
          name: option.name,
          price: option.price,
          allergens: option.allergens,
        ),
    ];
    await boss(saveOptionGroup, milk(id: group.id, options: same));
    await boss(saveOptionGroup, milk(id: group.id, max: 2, options: same));
    await boss(saveOptionGroup, milk(id: group.id, options: [same.first]));
    final item = (await menu()).categories.first.items.first;
    await boss(
      saveMenuItem,
      SaveMenuItemRequest(
        id: item.id,
        categoryId: (await menu()).categories.first.id,
        name: item.name,
        description: item.description,
        price: item.price,
        allergens: item.allergens,
        optionGroupIds: [group.id],
      ),
    );
    await boss(deleteOptionGroup, MenuEntryIdRequest(group.id));
    final snacks = _en('Snacks');
    final name = _en('Milk');
    expect(
      [
        for (final (kind, _, change) in await since(const [], .menu))
          (kind, change),
      ],
      [
        (ActivityKind.menuCategoryAdded, ActivityChangeDto(item: snacks)),
        (
          ActivityKind.menuCategoryChanged,
          ActivityChangeDto(item: snacks, parts: const {.station}),
        ),
        (ActivityKind.menuCategoryDeleted, ActivityChangeDto(item: snacks)),
        (ActivityKind.optionGroupAdded, ActivityChangeDto(item: name)),
        (
          ActivityKind.optionGroupChanged,
          ActivityChangeDto(item: name, parts: const {.range}),
        ),
        (
          ActivityKind.optionGroupChanged,
          ActivityChangeDto(item: name, parts: const {.range, .options}),
        ),
        (
          ActivityKind.menuItemChanged,
          ActivityChangeDto(item: item.name, parts: const {.choices}),
        ),
        (ActivityKind.optionGroupDeleted, ActivityChangeDto(item: name)),
      ],
    );
  });

  test('who marked something as sold out, once', () async {
    final item = (await menu()).categories.first.items.firstWhere(
      (item) => item.isAvailable,
    );
    for (final isAvailable in [false, false, true]) {
      final result = await venue.waiter.call(
        setMenuItemAvailability,
        SetAvailabilityRequest(item.id, isAvailable: isAvailable),
      );
      expect(result.isOk, isTrue);
    }
    final change = ActivityChangeDto(item: item.name);
    expect(await since(const [], .menu), [
      (ActivityKind.soldOut, 'Ana', change),
      (ActivityKind.availableAgain, 'Ana', change),
    ]);
  });

  test('what is refused is not in it', () async {
    final category = (await menu()).categories.first;
    final results = [
      await venue.boss.call(
        deleteMenuCategory,
        MenuEntryIdRequest(category.id),
      ),
      await venue.boss.call(deleteMenuItem, const MenuEntryIdRequest('gone')),
      await venue.waiter.call(
        deleteMenuItem,
        MenuEntryIdRequest(category.items.first.id),
      ),
      await venue.boss.call(
        saveMenuItem,
        SaveMenuItemRequest(
          id: category.items.first.id,
          categoryId: category.id,
          name: _en('Another'),
          description: null,
          price: Money(minorUnits: 1, currencyCode: 'USD'),
          allergens: const {},
        ),
      ),
    ];
    expect(results.where((result) => result.isOk), isEmpty);
    expect(await log(.menu), isEmpty);
  });

  test('an import is one entry, if it changes anything', () async {
    final before = await menu();
    Future<MenuImportResult> import({MenuImportResult? accepted}) async =>
        (await venue.boss.call(
          importMenu,
          MenuImportRequest(
            text:
                'category_en,name_en,price,allergens\n'
                '${before.categories.first.name.resolve('en')},Tea,2.00,none\n',
            isWholeMenu: false,
            accepted: accepted,
          ),
        )).valueOrNull!;
    final seen = await import();
    expect(seen.problems, isEmpty);
    expect(await log(.menu), isEmpty);
    expect((await import(accepted: seen)).isDone, isTrue);
    expect((await import(accepted: await import())).isDone, isTrue);
    expect(await since(const [], .menu), [
      (
        ActivityKind.menuImported,
        admin,
        ActivityChangeDto(counts: (added: 1, changed: 0, removed: 0)),
      ),
    ]);
  });

  test('happy hours', () async {
    HappyHourDto happyHour({String? id, int percentOff = 50}) => HappyHourDto(
      id: id,
      days: const {.monday, .friday},
      hours: .parse(opens: '17:00', closes: '19:00'),
      percentOff: percentOff,
    );
    await boss(saveHappyHour, happyHour());
    final saved = await venue.boss.call(getHappyHours, _none);
    final id = saved.valueOrNull!.happyHours.single.id!;
    await boss(saveHappyHour, happyHour(id: id));
    await boss(saveHappyHour, happyHour(id: id, percentOff: 30));
    await boss(deleteHappyHour, HappyHourIdRequest(id));
    final now = ActivityChangeDto(happyHour: happyHour(id: id, percentOff: 30));
    expect(await since(const [], .menu), [
      (
        ActivityKind.happyHourAdded,
        admin,
        ActivityChangeDto(happyHour: happyHour(id: id)),
      ),
      (ActivityKind.happyHourChanged, admin, now),
      (ActivityKind.happyHourDeleted, admin, now),
    ]);
  });

  test('leaves out what only a newer server knows', () async {
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    await pool.execute(
      "INSERT INTO staff_changes (kind, details) VALUES ('danced', '{}')",
    );
    final all = await venue.boss.call(
      getActivityLog,
      const ActivityLogRequest(),
    );
    expect(
      all.valueOrNull!.entries.where((e) => e.kind.group == .menu),
      isEmpty,
    );
  });
}
