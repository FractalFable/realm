import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'open_venue.dart';

const _none = EmptyPayload();

/// Lunch, from Monday to Friday.
final _lunch = [
  WeeklyHoursDto(
    days: const {.monday, .tuesday, .wednesday, .thursday, .friday},
    hours: .parse(opens: '11:00', closes: '15:00'),
  ),
];

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late DateTime now;
  late bool hasTimeZone;
  late MenuCategoryDto category;
  late MenuItemDto item;

  /// In summer, 11:00 in London is 10:00 UTC. 18 June 2029 is a Monday.
  DateTime at(int day, int hour, [int minute = 0]) =>
      DateTime.utc(2029, 6, 17 + day, hour - 1, minute);
  Future<MenuDto> menu() async =>
      (await venue.guest.call(getMenu, _none)).valueOrNull!;
  Future<MenuCategoryDto> seen() async =>
      (await menu()).categories.firstWhere((other) => other.id == category.id);

  setUp(() async {
    now = at(1, 12);
    hasTimeZone = true;
    venue = await openVenue(
      postgres,
      clock: () => now,
      hasTimeZone: () => hasTimeZone,
    );
    category = (await menu()).categories.firstWhere(
      (category) => category.items.any((item) => item.isAvailable),
    );
    item = category.items.firstWhere((item) => item.isAvailable);
  });

  Future<ApiResult<void>> save(List<WeeklyHoursDto>? hours, {Browser? who}) =>
      (who ?? venue.boss).call(
        saveMenuCategory,
        SaveMenuCategoryRequest(
          id: category.id,
          name: category.name,
          hours: hours,
        ),
      );
  Future<ApiResult<OrderDto>> order({OrderToken? token}) => venue.guest.call(
    placeOrder,
    PlaceOrderRequest(
      pickupName: 'Eva',
      token: token ?? .random(),
      items: [OrderItemRequest(itemId: item.id, quantity: 1)],
      note: null,
      expectedTotal: item.price,
    ),
  );

  test('admins set them, and other changes leave them alone', () async {
    expect((await save(_lunch)).isOk, isTrue);
    expect(await seen(), category.copyWith(hours: _lunch));
    // An app from before does not know about them.
    expect((await save(null)).isOk, isTrue);
    expect((await seen()).hours, _lunch);

    final weekend = WeeklyHoursDto(
      days: const {.saturday},
      hours: .parse(opens: '22:00', closes: '02:00'),
    );
    expect((await save([weekend, ..._lunch])).isOk, isTrue);
    expect((await seen()).hours, [weekend, ..._lunch]);
    expect((await save(const [])).isOk, isTrue);
    expect(await seen(), category);

    for (final (who, code) in [
      (venue.waiter, ApiErrorCode.forbidden),
      (venue.guest, ApiErrorCode.unauthorized),
    ]) {
      expect((await save(_lunch, who: who)).errorOrNull?.code, code);
    }
    final tooMany = await save([
      for (var i = 0; i <= maxServingHours; i++) _lunch.single,
    ]);
    expect(tooMany.errorOrNull?.fieldErrors, {'hours': 'tooMany'});
    expect(await seen(), category);

    final log = (await venue.boss.call(
      getActivityLog,
      const ActivityLogRequest(),
    )).valueOrNull!;
    expect(
      [
        for (final entry in log.entries)
          if (entry.kind == .menuCategoryChanged) entry.change?.parts,
      ],
      [
        for (var i = 0; i < 3; i++) {ChangedPart.hours},
      ],
    );
  });

  test('without a time zone, there are none, and they do not count', () async {
    now = at(1, 16);
    hasTimeZone = false;
    expect((await save(_lunch)).errorOrNull?.fieldErrors, {
      'hours': 'timeZone',
    });
    expect((await save(const [])).isOk, isTrue);
    hasTimeZone = true;
    await save(_lunch);
    expect((await seen()).isServedNow, isFalse);
    hasTimeZone = false;
    expect((await seen()).isServedNow, isTrue);
    expect((await order()).isOk, isTrue);
  });

  test('the clock is there once an admin has set the time zone', () async {
    final features = await venue.database.features(
      FeaturesDto(
        wanted: const {},
        timeZone: null,
        weatherPlace: null,
        weatherSource: .metNorway,
        usableWeatherSources: const {},
      ),
      openWeather: (_, _) => throw UnimplementedError(),
    );
    expect(await venue.database.localTimeOf(features), isNull);
    final changed = await features.change(
      const ChangeFeatureRequest(
        feature: .happyHour,
        isOn: true,
        timeZone: 'Asia/Tokyo',
      ),
      by: (await venue.boss.call(
        getActivityLog,
        const ActivityLogRequest(),
      )).valueOrNull!.people.first.accountId,
    );
    expect(changed.isOk, isTrue);
    // There is no summer time in Tokyo.
    final ahead = (await venue.database.localTimeOf(features))!
        .difference(DateTime.timestamp());
    expect(ahead.inMinutes, closeTo(9 * 60, 1));
  });

  test('guests order within them, by the clock on the wall', () async {
    await save(_lunch);
    for (final (time, isServed) in [
      (at(1, 10, 59), false),
      (at(1, 11), true),
      (at(1, 14, 59), true),
      (at(1, 15), false),
      (at(6, 12), false),
    ]) {
      now = time;
      expect((await seen()).isServedNow, isServed, reason: '$time');
      final result = await order();
      expect(result.isOk, isServed, reason: '$time');
      if (!isServed) {
        expect(result.errorOrNull?.code, ApiErrorCode.conflict);
        expect(result.errorOrNull?.fieldErrors, {'items': 'notServed'});
      }
    }
  });

  test('an order from just before stays, and staff can add to it', () async {
    await save(_lunch);
    now = at(1, 14, 59);
    final token = OrderToken.random();
    final placed = (await order(token: token)).valueOrNull!;
    now = at(1, 15);
    expect((await order(token: token)).valueOrNull, placed);
    final taken = await venue.waiter.call(
      takeOrder,
      TakeOrderRequest(
        pickupName: 'Eva',
        token: .random(),
        items: [OrderItemRequest(itemId: item.id, quantity: 1)],
        note: null,
        expectedTotal: item.price,
      ),
    );
    expect(taken.isOk, isTrue);
  });

  test('a spreadsheet leaves them alone, and a menu file sets them', () async {
    await save(_lunch);
    final text =
        'category_en,name_en,price,allergens\n'
        '${category.name.resolve('en')},Soup of the day,7,none\n';
    Future<MenuImportResult> send(MenuImportResult? accepted) async =>
        (await venue.boss.call(
          importMenu,
          MenuImportRequest(text: text, isWholeMenu: true, accepted: accepted),
        )).valueOrNull!;
    expect((await send(await send(null))).isDone, isTrue);
    final after = await seen();
    expect(after.hours, _lunch);
    expect(after.items, hasLength(1));

    final file = MenuDto(
      categories: [
        after.copyWith(id: 'lunch'),
        after.copyWith(
          id: 'late',
          hours: const [],
          items: [item.copyWith(optionGroupIds: const [])],
        ),
      ],
    );
    for (var i = 0; i < 2; i++) {
      await venue.database.menu.replace(file);
      expect(await venue.database.menu.load(), file);
    }
    // They go with their category.
    await venue.boss.call(deleteMenuItem, MenuEntryIdRequest(item.id));
    await venue.boss.call(deleteMenuCategory, const MenuEntryIdRequest('late'));
    await venue.boss.call(
      deleteMenuItem,
      MenuEntryIdRequest(after.items.single.id),
    );
    final gone = await venue.boss.call(
      deleteMenuCategory,
      const MenuEntryIdRequest('lunch'),
    );
    expect(gone.isOk, isTrue);
    expect((await menu()).categories, isEmpty);
  });

  test('a menu from before is served all the time', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0046') < 0) {
        file.copySync('${old.path}/$name');
      }
    }
    Future<TavernDatabase> migrated(Directory migrations) async =>
        (await TavernDatabase.open(
          {'DATABASE_URL': url},
          defaultMigrations: migrations,
          defaultAuthMigrations: Directory(
            '../../packages/realm_auth/migrations',
          ),
        ))!;
    await (await migrated(old)).close();
    final pool = openDatabase(url);
    addTearDown(pool.close);
    await pool.execute(
      'INSERT INTO menu_categories (id, position, name) '
      """VALUES ('food', 0, '{"en": "Food"}')""",
    );
    final after = await migrated(Directory('migrations'));
    addTearDown(after.close);
    expect((await after.menu.load()).categories.single.hours, isEmpty);
  });
}
