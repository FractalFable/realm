import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

Money _eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

HappyHourDto _hour({
  Set<Weekday> days = const {.monday},
  String starts = '17:00',
  String ends = '19:00',
  int percentOff = 20,
  Set<String>? categories,
}) => HappyHourDto(
  id: 'h1',
  days: days,
  hours: .parse(opens: starts, closes: ends),
  percentOff: percentOff,
  categoryIds: categories,
);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  test('survives the wire', () {
    final all = HappyHoursDto(
      isOn: true,
      happyHours: [
        _hour(days: {.sunday, .monday}, categories: {'beer', 'wine'}),
        _hour(starts: '22:00', ends: '02:00'),
      ],
    );
    final copy = HappyHoursDto.fromJson(_wire(all.toJson()));
    expect(copy, all);
    expect(copy.hashCode, all.hashCode);
    expect(copy.happyHours.first.days, [Weekday.monday, Weekday.sunday]);
    expect(_hour(), isNot(_hour(categories: {'beer'})));
  });

  test('refuses what makes no sense', () {
    final json = _hour(categories: {'beer'}).toJson();
    for (final (field, value) in [
      ('days', const <Object>[]),
      ('days', const ['someday']),
      ('percentOff', 0),
      ('percentOff', 101),
      ('percentOff', 12.5),
      ('categoryIds', const <Object>[]),
      ('categoryIds', const [1]),
      ('starts', '24:00'),
      ('ends', '7 pm'),
    ]) {
      expect(
        () => HappyHourDto.fromJson(_wire({...json, field: value})),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field)),
        reason: '$field: $value',
      );
    }
  });

  test('is on from its start until just before its end', () {
    // The first of January 2029 is a Monday.
    DateTime at(int day, int hour, int minute) =>
        DateTime.utc(2029, 1, day, hour, minute, 59);
    for (final (happyHour, time, isOn) in [
      (_hour(), at(1, 16, 59), false),
      (_hour(), at(1, 17, 0), true),
      (_hour(), at(1, 18, 59), true),
      (_hour(), at(1, 19, 0), false),
      (_hour(), at(2, 17, 0), false),
      // Past midnight, and from Sunday to Monday.
      (_hour(starts: '22:00', ends: '02:00'), at(2, 1, 59), true),
      (_hour(starts: '22:00', ends: '02:00'), at(2, 2, 0), false),
      (_hour(starts: '22:00', ends: '02:00'), at(1, 1, 0), false),
      (
        _hour(days: {.sunday}, starts: '22:00', ends: '02:00'),
        at(1, 1, 0),
        true,
      ),
      // All day.
      (_hour(starts: '00:00', ends: '00:00'), at(1, 23, 59), true),
      (_hour(starts: '00:00', ends: '00:00'), at(2, 0, 0), false),
    ]) {
      expect(happyHour.isOnAt(time), isOn, reason: '$happyHour at $time');
    }
  });

  test('the lowest price counts', () {
    final both = [
      _hour(),
      _hour(percentOff: 50, categories: {'beer'}),
    ];
    expect(both.priceNow('beer', _eur(380)), _eur(190));
    expect(both.priceNow('wine', _eur(380)), _eur(304));
    expect([both.last].priceNow('wine', _eur(380)), isNull);
    expect(both.priceNow('beer', _eur(0)), isNull); // It cannot cost less.
    expect(const <HappyHourDto>[].priceNow('beer', _eur(380)), isNull);
  });

  test('a menu and a cart have the prices of now', () {
    final lager = MenuItemDto(
      id: 'lager',
      name: LocalizedText(const {'en': 'Lager'}),
      price: _eur(380),
      optionGroupIds: const ['size'],
    );
    final large = MenuOptionDto(
      id: 'large',
      name: LocalizedText(const {'en': 'Large'}),
      price: _eur(120),
    );
    final menu = MenuDto(
      categories: [
        MenuCategoryDto(id: 'beer', name: lager.name, items: [lager]),
      ],
      optionGroups: [
        OptionGroupDto(
          id: 'size',
          name: large.name,
          min: 0,
          max: 1,
          options: [large],
        ),
      ],
    );
    final now = menu.during([_hour(percentOff: 50)]);
    final item = now.categories.single.items.single;
    // The price to edit stays.
    expect((item.price, item.priceNow), (_eur(380), _eur(190)));
    expect(MenuDto.fromJson(_wire(now.toJson())), now);
    expect(now, isNot(menu));
    expect(
      now.during([
        _hour(categories: {'wine'}),
      ]),
      menu,
    );
    expect(now.during(const []), menu);
    expect(
      now.withoutOptions().categories.single.items.single.priceNow,
      _eur(190),
    );
    final cart = Cart().withQuantity(CartItem(lager, [large]), 2);
    expect(cart.total, _eur(1000));
    expect(cart.withMenu(now).total, _eur(620)); // Extras stay as they are.
    for (final bad in [380, 381, -1]) {
      expect(
        () => lager.copyWith(priceNow: () => _eur(bad)),
        throwsArgumentError,
      );
    }
  });
}
