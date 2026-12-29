import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

final _lunch = [
  WeeklyHoursDto(
    days: const {.friday, .monday},
    hours: .parse(opens: '11:00', closes: '15:00'),
  ),
  WeeklyHoursDto(
    days: const {.sunday},
    hours: .parse(opens: '22:00', closes: '02:00'),
  ),
];

MenuItemDto _item(String id) => MenuItemDto(
  id: id,
  name: LocalizedText({'en': id}),
  price: Money(minorUnits: 900, currencyCode: 'EUR'),
);

final _menu = MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'lunch',
      name: LocalizedText(const {'en': 'Lunch'}),
      items: [_item('soup')],
      hours: _lunch,
    ),
    MenuCategoryDto(
      id: 'drinks',
      name: LocalizedText(const {'en': 'Drinks'}),
      items: [_item('water')],
    ),
  ],
);

// 18 June 2029 is a Monday.
DateTime _at(int day, int hour) => DateTime.utc(2029, 6, 17 + day, hour);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  test('survive the wire, and older menus have none', () {
    final closed = _menu.servedAt(_at(1, 16));
    for (final menu in [_menu, closed]) {
      final copy = MenuDto.fromJson(_wire(menu.toJson()));
      expect((copy, copy.hashCode), (menu, menu.hashCode));
    }
    expect(closed, isNot(_menu));
    expect(_lunch.first.days, [Weekday.monday, Weekday.friday]);
    expect(_menu.categories.last.toJson().keys, [
      'id',
      'name',
      'station',
      'items',
    ]);
    for (final hours in [null, const <WeeklyHoursDto>[], _lunch]) {
      final request = SaveMenuCategoryRequest(
        id: 'lunch',
        name: _menu.categories.first.name,
        hours: hours,
      );
      final copy = SaveMenuCategoryRequest.fromJson(_wire(request.toJson()));
      expect(copy.hours, hours);
    }
  });

  test('refuse what makes no sense', () {
    final json = _lunch.first.toJson();
    for (final (field, value) in [
      ('days', const <Object>[]),
      ('days', const ['someday']),
      ('starts', '24:00'),
      ('ends', '3 pm'),
    ]) {
      expect(
        () => WeeklyHoursDto.fromJson(_wire({...json, field: value})),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field)),
      );
    }
  });

  test('have a short text', () {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    for (final (days, text) in <(Set<Weekday>, String)>[
      ({.monday}, 'Mon'),
      ({.saturday, .sunday}, 'Sat, Sun'),
      ({.monday, .tuesday, .wednesday, .friday}, 'Mon–Wed, Fri'),
      ({.sunday, .monday}, 'Mon, Sun'),
      ({...Weekday.values}, 'Mon–Sun'),
    ]) {
      final hours = WeeklyHoursDto(
        days: days,
        hours: .parse(opens: '22:00', closes: '02:00'),
      );
      expect(hours.describe(names), '$text 22:00–02:00');
    }
  });

  test('a category has only so many', () {
    final category = _menu.categories.first;
    List<WeeklyHoursDto> some(int count) => .filled(count, _lunch.first);
    final most = category.copyWith(hours: some(maxServingHours));
    expect(MenuCategoryDto.fromJson(_wire(most.toJson())), most);
    expect(
      () => MenuCategoryDto.fromJson({
        ..._wire(category.toJson()),
        'hours': [
          for (final hours in some(maxServingHours + 1)) hours.toJson(),
        ],
      }),
      throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'hours')),
    );
  });

  test('say what guests can order, and staff can always', () {
    final [soup] = _menu.categories.first.items;
    final [water] = _menu.categories.last.items;
    for (final (time, isServed) in [
      (_at(1, 10), false),
      (_at(1, 11), true),
      (_at(1, 15), false),
      (_at(2, 12), false),
      (_at(5, 12), true),
      (_at(7, 23), true),
      (_at(8, 1), true),
      (null, true),
    ]) {
      final menu = _menu.servedAt(time);
      expect(menu.canOrder(soup), isServed, reason: '$time');
      expect(menu.canOrder(soup, atAnyTime: true), isTrue);
      expect(menu.canOrder(water), isTrue);

      final cart = Cart()
          .withQuantity(CartItem(soup), 1)
          .withQuantity(CartItem(water), 1);
      expect(cart.withMenu(menu).count, isServed ? 2 : 1);
      expect(cart.withMenu(menu, atAnyTime: true).count, 2);
      final again = cart.toRequests().fold(
        Cart(),
        (cart, request) => cart.withRequest(request, menu),
      );
      expect(again.count, isServed ? 2 : 1);
    }
  });
}
