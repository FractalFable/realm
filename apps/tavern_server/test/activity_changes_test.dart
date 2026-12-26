import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

import 'open_venue.dart';
import 'sample_png.dart';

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

  test('branding and the logo', () async {
    const look = SaveBrandingRequest(
      name: 'Example Bar',
      primaryColorArgb: 0xFF6B2D5C,
      tagline: null,
    );
    await boss(saveBranding, look);
    await boss(saveBranding, look); // As it was.
    await boss(
      saveBranding,
      const SaveBrandingRequest(
        name: 'Example Venue',
        primaryColorArgb: 0xFF6B2D5C,
        tagline: 'Since 1999',
      ),
    );
    await boss(deleteLogo, _none); // There is none.
    for (var i = 0; i < 2; i++) {
      await boss(setLogo, SetLogoRequest(logo: samplePng()));
    }
    await boss(deleteLogo, _none);
    expect(await since(const [], .settings), [
      (
        ActivityKind.brandingChanged,
        admin,
        ActivityChangeDto(name: 'Example Bar', parts: const {.name, .color}),
      ),
      (
        ActivityKind.brandingChanged,
        admin,
        ActivityChangeDto(
          name: 'Example Venue',
          oldName: 'Example Bar',
          parts: const {.name, .tagline},
        ),
      ),
      (ActivityKind.logoChanged, admin, ActivityChangeDto()),
      (ActivityKind.logoDeleted, admin, ActivityChangeDto()),
    ]);
  });

  test('opening hours', () async {
    final week = SaveWeeklyHoursRequest({
      .monday: [.parse(opens: '08:00', closes: '22:00')],
    });
    await boss(saveWeeklyHours, week);
    await boss(saveWeeklyHours, week); // As it was.
    final [first, second, third] = [
      for (var day = 24; day < 27; day++) DateTime.utc(2030, 12, day),
    ];
    SpecialDayDto closed(DateTime date) => SpecialDayDto(date: date);
    await boss(
      changeSpecialDays,
      ChangeSpecialDaysRequest(add: [closed(first), closed(second)]),
    );
    // One stays as it was, one goes, and one is new.
    await boss(
      changeSpecialDays,
      ChangeSpecialDaysRequest(
        remove: [first, second],
        add: [closed(second), closed(third)],
      ),
    );
    final taken = await venue.boss.call(
      changeSpecialDays,
      ChangeSpecialDaysRequest(add: [closed(first), closed(third)]),
    );
    expect(taken.errorOrNull?.code, ApiErrorCode.conflict);
    expect(await since(const [], .settings), [
      (ActivityKind.weeklyHoursChanged, admin, ActivityChangeDto()),
      (
        ActivityKind.specialDaysChanged,
        admin,
        ActivityChangeDto(days: [first, second]),
      ),
      (
        ActivityKind.specialDaysChanged,
        admin,
        ActivityChangeDto(days: [first, third]),
      ),
    ]);
  });

  test('tables, and never the code of one', () async {
    venue = await openVenue(postgres, venueCode: true);
    Future<TableDto> only() async =>
        (await venue.boss.call(getTables, _none)).valueOrNull!.tables.single;
    await boss(
      saveTable,
      const SaveTableRequest(id: null, name: '7', zone: null),
    );
    final TableDto(:id, code: oldCode) = await only();
    for (var i = 0; i < 2; i++) {
      await boss(saveTable, SaveTableRequest(id: id, name: '8', zone: 'Bar'));
      await boss(
        saveFloorPlan,
        SavePlanRequest({id: const TableSpot(x: 0, y: 0)}),
      );
    }
    await boss(renewTableCode, TableIdRequest(id));
    final newCode = (await only()).code;
    final renewed = await venue.waiter.call(renewVenueCode, _none);
    await boss(deleteTable, TableIdRequest(id));
    final gone = await venue.boss.call(deleteTable, TableIdRequest(id));
    expect(gone.errorOrNull?.code, ApiErrorCode.notFound);
    const before = GuestTableDto(name: '7', zone: null);
    const after = GuestTableDto(name: '8', zone: 'Bar');
    expect(await since(const [], .settings), [
      (ActivityKind.tableAdded, admin, ActivityChangeDto(table: before)),
      (
        ActivityKind.tableChanged,
        admin,
        ActivityChangeDto(table: after, oldTable: before),
      ),
      (ActivityKind.floorPlanChanged, admin, ActivityChangeDto()),
      (ActivityKind.tableCodeRenewed, admin, ActivityChangeDto(table: after)),
      (ActivityKind.venueCodeRenewed, 'Ana', ActivityChangeDto()),
      (ActivityKind.tableDeleted, admin, ActivityChangeDto(table: after)),
    ]);
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    final rows = await pool.execute('SELECT s::text FROM staff_changes s');
    for (final secret in [
      oldCode.value,
      newCode.value,
      renewed.valueOrNull!.code.value,
    ]) {
      expect(rows.join(), isNot(contains(secret)));
    }
  });

  test('how sales go to the till', () async {
    final off = FiscalSettingsDto(
      isOn: false,
      cashMethodId: null,
      cardMethodId: null,
      articleIds: const {},
    );
    final ready = FiscalSettingsDto(
      isOn: false,
      cashMethodId: '1',
      cardMethodId: '2',
      articleIds: const {},
    );
    for (var i = 0; i < 2; i++) {
      await boss(
        saveFiscalSettings,
        SaveFiscalSettingsRequest(ready, before: off),
      );
    }
    expect(await since(const [], .settings), [
      (ActivityKind.tillChanged, admin, ActivityChangeDto()),
    ]);
  });

  test('staff accounts, and never an invite', () async {
    Future<void> update(UpdateStaffRequest request) async => expect(
      (await venue.boss.call(updateStaff, request)).errorOrNull,
      isNull,
    );
    final members = (await venue.boss.call(getStaff, _none)).valueOrNull!;
    final ana = members.members
        .firstWhere((member) => member.displayName == 'Ana')
        .accountId;
    final self = members.members
        .firstWhere((member) => member.displayName == null)
        .accountId;
    for (var i = 0; i < 2; i++) {
      await update(.rename(ana, 'Ana K.'));
      await update(.setRole(ana, .admin));
      await update(.setDisabled(ana, isDisabled: true));
    }
    await update(.setDisabled(ana, isDisabled: false));
    final invite = await venue.boss.call(inviteStaffAgain, StaffIdRequest(ana));
    await boss(setIdleLimit, const IdleLimitRequest(60));
    await update(.rename(self, 'Boss'));
    // The only admin cannot stop being one, and nothing says that they did.
    final refused = await venue.boss.call(
      updateStaff,
      UpdateStaffRequest.setRole(self, .member),
    );
    expect(refused.errorOrNull?.code, ApiErrorCode.conflict);
    final now = ActivityChangeDto(name: 'Ana K.');
    expect(await since(const [], .staff), [
      for (final (kind, change) in [
        (
          ActivityKind.staffAdded,
          ActivityChangeDto(name: 'Ana', role: .member),
        ),
        (
          ActivityKind.staffRenamed,
          ActivityChangeDto(name: 'Ana K.', oldName: 'Ana'),
        ),
        (
          ActivityKind.staffRoleChanged,
          ActivityChangeDto(name: 'Ana K.', role: .admin),
        ),
        (ActivityKind.staffDisabled, now),
        (ActivityKind.staffEnabled, now),
        (ActivityKind.staffInvitedAgain, now),
        (ActivityKind.idleLimitChanged, ActivityChangeDto(minutes: 60)),
        (
          ActivityKind.staffRenamed,
          ActivityChangeDto(name: 'Boss', oldName: admin),
        ),
      ])
        (kind, 'Boss', change), // As they are called now.
    ]);
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    final rows = await pool.execute('SELECT s::text FROM staff_changes s');
    expect(rows.join(), isNot(contains(invite.valueOrNull!.token)));
  });

  test('leaves out what only a newer server knows', () async {
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    await pool.execute('''
INSERT INTO staff_changes (kind, details) VALUES ('danced', '{}'),
  ('featureOn', '{"feature": "karaoke", "parts": ["taste", "color"]}')''');
    final all = await venue.boss.call(
      getActivityLog,
      const ActivityLogRequest(),
    );
    expect(
      [
        for (final entry in all.valueOrNull!.entries)
          if (entry.kind.group != .staff) (entry.kind, entry.change),
      ],
      [
        (ActivityKind.featureOn, ActivityChangeDto(parts: const {.color})),
      ],
    );
  });
}
