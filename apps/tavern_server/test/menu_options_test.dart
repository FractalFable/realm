import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'open_venue.dart';

LocalizedText _en(String text) => LocalizedText({'en': text});

SaveMenuOption _option(
  String name, {
  String? id,
  int cents = 0,
  String currency = 'EUR',
}) => SaveMenuOption(
  id: id,
  name: _en(name),
  price: Money(minorUnits: cents, currencyCode: currency),
  allergens: const {.milk},
);

SaveOptionGroupRequest _group(
  List<SaveMenuOption> options, {
  String? id,
  String name = 'Extras',
  int min = 0,
  int max = 1,
}) => SaveOptionGroupRequest(
  id: id,
  name: _en(name),
  min: min,
  max: max,
  options: options,
);

SaveMenuItemRequest _lager({List<String>? groups, String? id = 'lager'}) =>
    SaveMenuItemRequest(
      id: id,
      categoryId: 'drinks',
      name: _en('Lager'),
      description: null,
      price: Money(minorUnits: 380, currencyCode: 'EUR'),
      allergens: const {.gluten},
      optionGroupIds: groups,
    );

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  setUp(() async => venue = await openVenue(postgres));

  Future<MenuDto> menu() async =>
      (await venue.guest.call(getMenu, const EmptyPayload())).valueOrNull!;
  Future<MenuItemDto> lager() async => (await menu()).categories
      .expand((category) => category.items)
      .firstWhere((item) => item.id == 'lager');
  Future<ApiResult<EmptyPayload>> save(SaveOptionGroupRequest group) =>
      venue.boss.call(saveOptionGroup, group);
  void expectOk(ApiResult<Object?> result) =>
      expect(result.errorOrNull, isNull);

  test('only admins change options, all staff mark them sold out', () async {
    expectOk(await save(_group([_option('Lime')])));
    final before = (await menu()).optionGroups.single;
    final edits = <Future<ApiResult<EmptyPayload>> Function(Browser)>[
      (who) => who.call(saveOptionGroup, _group([_option('Ice')])),
      (who) => who.call(deleteOptionGroup, MenuEntryIdRequest(before.id)),
    ];
    for (final edit in edits) {
      expect(
        (await edit(venue.guest)).errorOrNull?.code,
        ApiErrorCode.unauthorized,
      );
      expect(
        (await edit(venue.waiter)).errorOrNull?.code,
        ApiErrorCode.forbidden,
      );
    }
    final soldOut = SetAvailabilityRequest(
      before.options.single.id,
      isAvailable: false,
    );
    final byGuest = await venue.guest.call(setMenuOptionAvailability, soldOut);
    expect(byGuest.errorOrNull?.code, ApiErrorCode.unauthorized);
    expect((await menu()).optionGroups, [before]);
    expectOk(await venue.waiter.call(setMenuOptionAvailability, soldOut));
    expect(
      (await menu()).optionGroups.single.options.single.isAvailable,
      isFalse,
    );
  });

  test('changing a group keeps what is sold out, and its ids', () async {
    expectOk(
      await save(_group([_option('Lime', cents: 30), _option('Ice')], max: 2)),
    );
    final OptionGroupDto(id: groupId, options: [lime, ice]) =
        (await menu()).optionGroups.single;
    expect(lime.price.minorUnits, 30);
    expect(lime.allergens, {Allergen.milk});
    await venue.waiter.call(
      setMenuOptionAvailability,
      SetAvailabilityRequest(ice.id, isAvailable: false),
    );
    expectOk(
      await save(
        _group(
          [
            _option('Crushed ice', id: ice.id),
            _option('Mint'),
            _option('Gone', id: 'of-another-group'),
          ],
          id: groupId,
          name: 'More',
          min: 1,
          max: 3,
        ),
      ),
    );
    final after = (await menu()).optionGroups.single;
    expect(
      (after.id, after.name, after.min, after.max),
      (groupId, _en('More'), 1, 3),
    );
    expect(after.options.map((o) => (o.name.resolve('en'), o.isAvailable)), [
      ('Crushed ice', false),
      ('Mint', true),
      ('Gone', true),
    ]);
    expect(after.options.first.id, ice.id);
    expect(after.options.last.id, isNot('of-another-group'));
  });

  test('items share groups, and keep them when an old app saves', () async {
    expectOk(await save(_group([_option('Lime')])));
    expectOk(await save(_group([_option('Big')], name: 'Size', min: 1)));
    final [extras, size] = [
      for (final group in (await menu()).optionGroups) group.id,
    ];
    expectOk(
      await venue.boss.call(saveMenuItem, _lager(groups: [size, extras])),
    );
    expect((await lager()).optionGroupIds, [size, extras]);
    expectOk(await venue.boss.call(saveMenuItem, _lager()));
    expect((await lager()).optionGroupIds, [size, extras]);
    expectOk(
      await venue.boss.call(saveMenuItem, _lager(id: null, groups: [extras])),
    );
    expect((await menu()).categories.first.items.last.optionGroupIds, [extras]);

    // Someone deletes a group while the form of an item is open.
    expectOk(
      await venue.boss.call(deleteOptionGroup, MenuEntryIdRequest(size)),
    );
    expect((await lager()).optionGroupIds, [extras]);
    expectOk(
      await venue.boss.call(saveMenuItem, _lager(groups: [size, extras])),
    );
    expect((await lager()).optionGroupIds, [extras]);
    expectOk(await venue.boss.call(saveMenuItem, _lager(groups: const [])));
    expect((await lager()).optionGroupIds, isEmpty);
  });

  test('refuses bad input, and what is no longer there', () async {
    final before = await menu();
    for (final (request, field) in [
      (_group([_option('Lime')], name: 'a\nb'), 'name'),
      (_group([_option('a' * 121)]), 'options'),
      (_group([_option('A', id: 'x'), _option('B', id: 'x')]), 'options'),
      (_group([_option('Lime')], max: 2), 'max'),
      (_group([_option('Lime')], min: -1), 'max'),
      (_group(const []), 'max'),
      (_group([_option('Lime', cents: -1)]), 'price'),
      (_group([_option('A'), _option('B', currency: 'USD')]), 'price'),
      (_group([_option('Lime', currency: 'USD')]), 'price'),
    ]) {
      final result = await save(request);
      expect(result.errorOrNull?.fieldErrors.keys, [field]);
    }
    for (final groups in [
      ['a', 'a'],
      ['nul\u0000'],
      [for (var i = 0; i <= maxOptionGroupsPerItem; i++) '$i'],
    ]) {
      final result = await venue.boss.call(
        saveMenuItem,
        _lager(groups: groups),
      );
      expect(result.errorOrNull?.fieldErrors.keys, ['optionGroupIds']);
    }
    for (final id in ['gone', 'nul\u0000']) {
      for (final result in [
        await save(_group([_option('Lime')], id: id)),
        await venue.boss.call(deleteOptionGroup, MenuEntryIdRequest(id)),
        await venue.waiter.call(
          setMenuOptionAvailability,
          SetAvailabilityRequest(id, isAvailable: true),
        ),
      ]) {
        expect(result.errorOrNull?.code, ApiErrorCode.notFound);
      }
    }
    expect(await menu(), before);
  });

  test('a venue without options does not see or change any', () async {
    final plain = await openVenue(postgres, itemOptions: false);
    final example = await plain.database.menu.load();
    final by = (await plain.database.staff.list()).members.first.accountId;
    await plain.database.menuEditing.saveOptionGroup(
      _group([_option('Lime')]),
      by: by,
    );
    final group = (await plain.database.menu.load()).optionGroups.single;
    await plain.database.menuEditing.saveItem(
      _lager(groups: [group.id]),
      by: by,
    );
    final seen = await plain.guest.call(getMenu, const EmptyPayload());
    expect(seen.valueOrNull!.optionGroups, isEmpty);
    expect(
      seen.valueOrNull!.categories.first.items.first.optionGroupIds,
      isEmpty,
    );
    expect(example.optionGroups, isEmpty);
    // An app that sends back what it sees takes nothing away.
    expectOk(await plain.boss.call(saveMenuItem, _lager(groups: const [])));
    final kept = await plain.database.menu.load();
    expect(kept.categories.first.items.first.optionGroupIds, [group.id]);
    final refused = await plain.boss.call(
      saveOptionGroup,
      _group([_option('Ice')]),
    );
    expect(refused.errorOrNull?.code, ApiErrorCode.notFound);
    expect(await plain.database.menu.load(), kept);
  });
}
