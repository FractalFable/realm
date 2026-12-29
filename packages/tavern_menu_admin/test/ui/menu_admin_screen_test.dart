import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_menu_admin/tavern_menu_admin.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample_menu.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_menu_admin_$name'));

void main() {
  late FakeMenuAdminRepository repository;
  setUp(() => repository = FakeMenuAdminRepository(sampleMenu));

  Future<void> pump(
    WidgetTester tester, {
    bool isAdmin = true,
    bool hasOptions = true,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = MenuAdminCubit(repository, onRefused: () {});
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: MenuAdminScreen(isAdmin: isAdmin, hasOptions: hasOptions),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String field, String text) async {
    await tester.enterText(_key('${field}_field'), text);
    await tester.pumpAndSettle(); // Scrolls to the field.
  }

  List<MenuItemDto> items([int category = 0]) =>
      repository.menu.categories[category].items;

  testWidgets('staff only see the menu and the sold-out switches', (
    tester,
  ) async {
    await pump(tester, isAdmin: false);
    expect(find.text('House lager'), findsOneWidget);
    expect(find.text('€3.80 · Gluten'), findsOneWidget);
    expect(find.text('Sold out'), findsOneWidget);
    expect(find.byIcon(RealmIcons.moreVertical), findsNothing);
    expect(_key('add_category_button'), findsNothing);

    await tap(tester, 'available_lager');
    expect(items().first.isAvailable, isFalse);
    expect(find.text('Sold out'), findsNWidgets(2));
  });

  testWidgets('what is not served at this time is not sold out', (
    tester,
  ) async {
    await pump(tester);
    final soldOut = find.text('Sold out').evaluate().length;
    repository.menu = repository.menu.copyWith(
      categories: [
        for (final category in repository.menu.categories)
          category.copyWith(isServedNow: false),
      ],
    );
    await tester.pumpWidget(const SizedBox());
    await pump(tester);
    expect(find.text('Sold out'), findsNWidgets(soldOut));
    expect(
      find.text('Guests cannot order it: too few choices are left'),
      findsNothing,
    );
  });

  testWidgets('a switch jumps back if the server says no', (tester) async {
    await pump(tester, isAdmin: false);
    final answer = Completer<void>();
    repository
      ..errors.add(offline)
      ..delay = answer.future;
    await tap(tester, 'available_lager');
    bool isOn() => tester.widget<RealmSwitch>(_key('available_lager')).value;
    expect(isOn(), isFalse);
    answer.complete();
    await tester.pumpAndSettle();
    expect(isOn(), isTrue);
    expect(find.textContaining('could not reach'), findsOneWidget);
  });

  testWidgets('nobody can type while it saves', (tester) async {
    await pump(tester);
    await tap(tester, 'category_menu_food');
    await tap(tester, 'addItem');
    await type(tester, 'name_sl', 'Juha');
    await type(tester, 'price', '4.5');
    final answer = Completer<void>();
    repository.delay = answer.future;
    await tester.tap(_key('save_button'));
    await tester.pump();
    for (final field in tester.widgetList<EditableText>(
      find.byType(EditableText),
    )) {
      expect(field.focusNode.canRequestFocus, isFalse);
    }
    answer.complete();
    await tester.pumpAndSettle();
    expect(_key('save_button'), findsNothing);
  });

  testWidgets('adds an item, once the form is right', (tester) async {
    await pump(tester);
    await tap(tester, 'category_menu_food');
    await tap(tester, 'addItem');
    await type(tester, 'price', '1.200');
    await tap(tester, 'save_button');
    expect(find.text('Enter a name in at least one language.'), findsWidgets);
    expect(find.text('Enter a price such as 4.55.'), findsOneWidget);

    await type(tester, 'name_sl', ' Juha ');
    await type(tester, 'price', '4,5');
    await tap(tester, 'allergen_celery');
    repository.errors.add(offline);
    await tap(tester, 'save_button');
    expect(_key('error'), findsOneWidget);
    await tap(tester, 'save_button');
    expect(_key('save_dialog'), findsNothing);
    final soup = items(1).single;
    expect(soup.name, LocalizedText(const {'sl': 'Juha'}));
    expect(soup.price, Money(minorUnits: 450, currencyCode: 'EUR'));
    expect(soup.allergens, {Allergen.celery});
    expect(soup.description, isNull);
  });

  testWidgets('saving an unchanged item changes nothing', (tester) async {
    repository.menu = MenuDto(
      categories: [
        for (final category in sampleMenu.categories)
          category.copyWith(
            items: [
              for (final item in category.items)
                item.copyWith(isAvailable: false),
            ],
          ),
      ],
    );
    final before = repository.menu;
    await pump(tester);
    await tap(tester, 'item_menu_lager');
    await tap(tester, 'edit');
    await tap(tester, 'save_button');
    expect(_key('save_dialog'), findsNothing);
    expect(repository.menu, before); // Also the French name.
  });

  testWidgets('an item gets texts in more languages', (tester) async {
    await pump(tester);
    await tap(tester, 'item_menu_lemonade');
    await tap(tester, 'edit');
    // The menu has German already, on another item.
    expect(find.text('Name in German'), findsOneWidget);
    expect(_key('add_de'), findsNothing);
    expect(_key('name_it_field'), findsNothing);
    await tap(tester, 'add_it');
    await tap(tester, 'add_hr');
    expect(_key('add_it'), findsNothing);
    await type(tester, 'name_it', 'Limonata');
    await type(tester, 'name_hr', 'x' * 121);
    await type(tester, 'description_it', 'Fresca');
    await tap(tester, 'save_button');
    expect(_key('save_dialog'), findsOneWidget); // One name is too long.
    await type(tester, 'name_hr', '');
    await tap(tester, 'save_button');
    expect(_key('save_dialog'), findsNothing);
    expect(
      items().last.name,
      LocalizedText(const {'en': 'Lemonade', 'it': 'Limonata'}),
    );
    expect(items().last.description, LocalizedText(const {'it': 'Fresca'}));
  });

  testWidgets('a category and its options get them too', (tester) async {
    repository.menu = milkMenu;
    await pump(tester);
    await tap(tester, 'category_menu_food');
    await tap(tester, 'edit');
    await tap(tester, 'add_hr');
    await type(tester, 'name_hr', 'Hrana');
    await tap(tester, 'save_button');
    expect(
      repository.menu.categories.last.name,
      LocalizedText(const {'en': 'Food', 'hr': 'Hrana'}),
    );
    await tap(tester, 'group_menu_milk');
    await tap(tester, 'edit');
    await tap(tester, 'add_it');
    await type(tester, 'name_it', 'Latte');
    await type(tester, 'option_0_name_it', 'Latte di mucca');
    await type(tester, 'option_1_name_hr', 'Zobeno mlijeko');
    await tap(tester, 'save_button');
    final group = repository.menu.optionGroups.single;
    expect(group.name, LocalizedText(const {'en': 'Milk', 'it': 'Latte'}));
    expect(group.options.map((option) => option.name), [
      LocalizedText(const {
        'en': "Cow's milk",
        'it': 'Latte di mucca',
        'fr': 'Lait',
      }),
      LocalizedText(const {'en': 'Oat milk', 'hr': 'Zobeno mlijeko'}),
    ]);
  });

  testWidgets('keeps the currency of the menu, also an old one', (
    tester,
  ) async {
    final old = lager.copyWith(
      price: Money(minorUnits: 380, currencyCode: 'HRK'),
    );
    repository.menu = MenuDto(
      categories: [
        sampleMenu.categories.first.copyWith(items: [old]),
      ],
    );
    await pump(tester);
    await tap(tester, 'item_menu_lager');
    await tap(tester, 'edit');
    await type(tester, 'price', '4');
    await tap(tester, 'save_button');
    expect(items().single.price, Money(minorUnits: 400, currencyCode: 'HRK'));
  });

  testWidgets('moves an item to another category', (tester) async {
    await pump(tester);
    await tap(tester, 'item_menu_lager');
    await tap(tester, 'edit');
    await tap(tester, 'category_field');
    await tester.tap(find.text('Food').last);
    await tester.pumpAndSettle();
    await tap(tester, 'save_button');
    expect(items(), [lemonade]);
    expect(items(1), [lager]);
  });

  testWidgets('an open menu stays with its item when others move', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'item_menu_lager');
    await repository.moveItem(const .new('lager', isUp: false));
    unawaited(
      tester.element(_key('item_menu_lager')).read<MenuAdminCubit>().refresh(),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'delete');
    await tap(tester, 'confirm_button');
    expect(items(), [lemonade]);
  });

  testWidgets('a tap next to the form keeps what is typed', (tester) async {
    await pump(tester);
    await tap(tester, 'add_category_button');
    await type(tester, 'name_en', 'Wine');
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.text('Wine'), findsOneWidget);
  });

  testWidgets('says who makes the items in a category', (tester) async {
    PrepStation station() => repository.menu.categories.last.station;
    await pump(tester);
    await tap(tester, 'add_category_button');
    await type(tester, 'name_en', 'Snacks');
    await tap(tester, 'station_field');
    await tester.tap(find.text('Kitchen').last);
    await tester.pumpAndSettle();
    await tap(tester, 'save_button');
    expect(station(), PrepStation.kitchen);

    final id = repository.menu.categories.last.id;
    await tap(tester, 'category_menu_$id');
    await tap(tester, 'edit');
    expect(find.text('Kitchen'), findsOneWidget);
    await tap(tester, 'station_field');
    await tester.tap(find.text('Bar').last);
    await tester.pumpAndSettle();
    await tap(tester, 'save_button');
    expect(station(), PrepStation.bar);
    expect(repository.menu.categories.last.name.resolve('en'), 'Snacks');
  });

  testWidgets('says when guests can order from a category', (tester) async {
    List<WeeklyHoursDto> hours() => repository.menu.categories.first.hours;
    final lunch = WeeklyHoursDto(
      days: const {.monday, .tuesday, .wednesday},
      hours: .parse(opens: '11:00', closes: '15:00'),
    );
    final late = WeeklyHoursDto(
      days: const {.saturday},
      hours: .parse(opens: '22:00', closes: '02:00'),
    );
    Future<void> open() async {
      await tap(tester, 'category_menu_drinks');
      await tap(tester, 'edit');
    }

    await pump(tester);
    await open();
    expect(find.textContaining('All the time'), findsOneWidget);
    await tap(tester, 'add_hours_button');
    await tap(tester, 'save_button');
    expect(find.text('Choose at least one day.'), findsOneWidget);
    expect(find.text('Enter a time such as 17:00.'), findsNWidgets(2));
    for (final day in lunch.days) {
      await tap(tester, 'hours_0_day_${day.name}');
    }
    await type(tester, 'hours_0_starts', '11');
    await type(tester, 'hours_0_ends', '15.00');
    await tap(tester, 'add_hours_button');
    await tap(tester, 'hours_1_day_saturday');
    await type(tester, 'hours_1_starts', '22:00');
    await type(tester, 'hours_1_ends', '2');
    expect(find.text('It ends on the next day.'), findsOneWidget);
    await tap(tester, 'save_button');
    expect(hours(), [lunch, late]);
    expect(find.text('Mon–Wed 11:00–15:00; Sat 22:00–02:00'), findsOneWidget);

    // The first one goes, and the second keeps what is in it.
    await open();
    await tap(tester, 'hours_0_remove_button');
    await tap(tester, 'save_button');
    expect(hours(), [late]);
    await open();
    await tap(tester, 'hours_0_remove_button');
    await tap(tester, 'save_button');
    expect(hours(), isEmpty);
  });

  testWidgets('a new category can have hours from the start', (tester) async {
    await pump(tester);
    await tap(tester, 'add_category_button');
    await type(tester, 'name_en', 'Lunch');
    await tap(tester, 'add_hours_button');
    await tap(tester, 'hours_0_day_friday');
    await type(tester, 'hours_0_starts', '11:00');
    await type(tester, 'hours_0_ends', '15:00');
    await tap(tester, 'save_button');
    expect(repository.menu.categories.last.hours, hasLength(1));
  });

  testWidgets('hours need a time zone, and nothing typed gets lost', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'category_menu_drinks');
    await tap(tester, 'edit');
    await tap(tester, 'add_hours_button');
    await tap(tester, 'hours_0_day_friday');
    await type(tester, 'hours_0_starts', '11:00');
    await type(tester, 'hours_0_ends', '15:00');
    repository.errors.add(
      ApiError(
        code: .validationFailed,
        message: 'Check hours.',
        fieldErrors: const {'hours': 'timeZone'},
      ),
    );
    await tap(tester, 'save_button');
    expect(find.textContaining('does not know your time zone'), findsOneWidget);
    expect(find.text('11:00'), findsOneWidget);
    await tap(tester, 'save_button');
    expect(repository.menu.categories.first.hours, hasLength(1));
  });

  testWidgets('a rename leaves hours that somebody else has set', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'category_menu_drinks');
    await tap(tester, 'edit');
    final lunch = WeeklyHoursDto(
      days: const {.monday},
      hours: .parse(opens: '11:00', closes: '15:00'),
    );
    final [drinks, ...others] = repository.menu.categories;
    repository.menu = repository.menu.copyWith(
      categories: [
        drinks.copyWith(hours: [lunch]),
        ...others,
      ],
    );
    await type(tester, 'name_en', 'Cold drinks');
    await tap(tester, 'save_button');
    final now = repository.menu.categories.first;
    expect(now.name.resolve('en'), 'Cold drinks');
    expect(now.hours, [lunch]);
  });

  testWidgets('there are only so many hours', (tester) async {
    await pump(tester);
    await tap(tester, 'category_menu_drinks');
    await tap(tester, 'edit');
    for (var i = 0; i < maxServingHours; i++) {
      await tap(tester, 'add_hours_button');
    }
    expect(_key('add_hours_button'), findsNothing);
  });

  testWidgets('moves and deletes items', (tester) async {
    await pump(tester);
    await tap(tester, 'item_menu_lager');
    expect(_key('up'), findsNothing);
    await tap(tester, 'down');
    expect(items(), [lemonade, lager]);

    await tap(tester, 'item_menu_lager');
    await tap(tester, 'delete');
    await tap(tester, 'cancel_button');
    expect(items(), hasLength(2));
    await tap(tester, 'item_menu_lager');
    await tap(tester, 'delete');
    await tap(tester, 'confirm_button');
    expect(items(), [lemonade]);
  });

  testWidgets('adds, renames, moves, and deletes categories', (tester) async {
    await pump(tester);
    await tap(tester, 'add_category_button');
    await type(tester, 'name_en', 'Wine');
    await tap(tester, 'save_button');
    final id = repository.menu.categories.last.id;
    await tap(tester, 'category_menu_$id');
    await tap(tester, 'edit');
    await type(tester, 'name_en', 'x' * 121);
    await tap(tester, 'save_button');
    expect(find.text('Enter up to 120 characters.'), findsOneWidget);
    await type(tester, 'name_en', 'Wines');
    await tap(tester, 'save_button');
    await tap(tester, 'category_menu_$id');
    await tap(tester, 'up');
    expect(
      [for (final c in repository.menu.categories) c.name.resolve('en')],
      ['Drinks', 'Wines', 'Food'],
    );
    await tap(tester, 'category_menu_$id');
    await tap(tester, 'delete');
    await tap(tester, 'confirm_button');
    await tap(tester, 'category_menu_drinks');
    await tap(tester, 'delete');
    expect(find.textContaining('Delete the items'), findsOneWidget);
    expect(repository.menu, sampleMenu);
  });

  testWidgets('starts an empty menu, in any currency', (tester) async {
    repository.menu = MenuDto(categories: const []);
    await pump(tester);
    expect(find.textContaining('Start with a category'), findsOneWidget);
    await tap(tester, 'add_category_button');
    await type(tester, 'name_en', 'Drinks');
    await tap(tester, 'save_button');
    await tap(tester, 'category_menu_${repository.menu.categories.single.id}');
    await tap(tester, 'addItem');
    await type(tester, 'name_en', 'Sake');
    await type(tester, 'currency', 'yen');
    await tap(tester, 'save_button');
    expect(find.text('Enter three letters, such as EUR.'), findsOneWidget);
    await type(tester, 'currency', 'jpy');
    await type(tester, 'price', '4.50');
    await tap(tester, 'save_button');
    expect(find.text('Enter a price such as 4.'), findsOneWidget);
    await type(tester, 'price', '900');
    await tap(tester, 'save_button');
    expect(items().single.price, Money(minorUnits: 900, currencyCode: 'JPY'));
  });

  testWidgets('all staff can mark an option as sold out', (tester) async {
    repository.menu = milkMenu;
    await pump(tester, isAdmin: false);
    expect(find.text('Pick 1'), findsOneWidget);
    expect(find.text('free · Milk'), findsOneWidget);
    expect(find.text('+€0.50'), findsOneWidget);
    expect(_key('add_group_button'), findsNothing);
    expect(_key('group_menu_milk'), findsNothing);
    await tap(tester, 'available_oat');
    expect(repository.menu.optionGroups.single.options.last.isAvailable, false);
    expect(find.text('+€0.50 · Sold out'), findsOneWidget);
  });

  testWidgets('a venue without options sees nothing about them', (
    tester,
  ) async {
    repository.menu = milkMenu;
    await pump(tester, hasOptions: false);
    expect(find.text('House lager'), findsOneWidget);
    expect(find.text('Choices and extras'), findsNothing);
    expect(find.text('Oat milk'), findsNothing);
  });

  testWidgets('adds a group of options, once the form is right', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'add_group_button');
    await type(tester, 'option_0_price', 'x');
    await tap(tester, 'save_button');
    expect(
      find.text('Enter a name in at least one language.'),
      findsNWidgets(9), // Three names, also in German, as on the menu.
    );
    expect(find.text('Enter a price such as 4.55.'), findsOneWidget);

    await type(tester, 'name_en', 'Extras');
    await type(tester, 'option_0_name_en', 'Cheese');
    await type(tester, 'option_0_price', '1.20');
    await tap(tester, 'option_0_allergen_milk');
    await type(tester, 'option_1_name_en', 'Bacon');
    await tap(tester, 'add_option_button');
    await type(tester, 'option_2_name_sl', 'Čebula');
    await tap(tester, 'max_field');
    await tester.tap(find.text('3').last);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: _key('max_field'), matching: find.text('3')),
      findsOneWidget,
    );
    await tap(tester, 'min_field');
    await tester.tap(find.text('0').last);
    await tester.pumpAndSettle();
    await tap(tester, 'option_1_up_button');
    repository.errors.add(offline);
    await tap(tester, 'save_button');
    expect(_key('error'), findsOneWidget);
    await tap(tester, 'save_button');
    expect(_key('save_dialog'), findsNothing);

    final group = repository.menu.optionGroups.single;
    expect((group.min, group.max), (0, 3));
    expect(
      [for (final option in group.options) option.name.resolve('en')],
      ['Bacon', 'Cheese', 'Čebula'],
    );
    expect(
      [for (final option in group.options) option.price.minorUnits],
      [0, 120, 0],
    );
    expect(group.options[1].allergens, {Allergen.milk});
    expect(find.text('Optional, up to 3'), findsOneWidget);
  });

  testWidgets('no group asks for more than it has', (tester) async {
    repository.menu = milkMenu;
    await pump(tester);
    await tap(tester, 'group_menu_milk');
    await tap(tester, 'edit');
    await tap(tester, 'min_field');
    await tester.tap(find.text('2').last);
    await tester.pumpAndSettle();
    await tap(tester, 'save_button');
    expect(find.textContaining('at least as many as above'), findsOneWidget);
    await tap(tester, 'option_0_remove_button');
    expect(_key('option_0_remove_button'), findsNothing);
    await tap(tester, 'save_button');
    final group = repository.menu.optionGroups.single;
    expect((group.min, group.max), (1, 1));
    expect(group.options, [oat]);
  });

  testWidgets('saving an unchanged group changes nothing', (tester) async {
    repository.menu = milkMenu.withOptionAvailability(
      'oat',
      isAvailable: false,
    );
    final before = repository.menu;
    await pump(tester);
    await tap(tester, 'group_menu_milk');
    await tap(tester, 'edit');
    await tap(tester, 'save_button');
    expect(_key('save_dialog'), findsNothing);
    expect(repository.menu, before);
  });

  testWidgets('admins say what guests can choose about an item', (
    tester,
  ) async {
    repository.menu = milkMenu;
    await pump(tester);
    expect(find.text('Milk'), findsNWidgets(2)); // The item, and the group.
    for (final (id, expected) in [
      ('lemonade', ['milk']),
      ('lager', <String>[]),
    ]) {
      await tap(tester, 'item_menu_$id');
      await tap(tester, 'edit');
      await tap(tester, 'group_milk');
      await tap(tester, 'save_button');
      final item = items().firstWhere((item) => item.id == id);
      expect(item.optionGroupIds, expected);
    }
  });

  testWidgets('says when too few choices are left', (tester) async {
    repository.menu = milkMenu;
    await pump(tester, isAdmin: false);
    await tap(tester, 'available_oat');
    expect(find.textContaining('too few choices'), findsNothing);
    await tap(tester, 'available_cow');
    expect(find.textContaining('too few choices'), findsOneWidget);
  });

  testWidgets('without options, an item keeps the ones it has', (tester) async {
    repository.menu = milkMenu;
    await pump(tester, hasOptions: false);
    await tap(tester, 'item_menu_lager');
    await tap(tester, 'edit');
    expect(_key('group_milk'), findsNothing);
    await tap(tester, 'save_button');
    expect(repository.menu, milkMenu);
  });

  testWidgets('deletes a group', (tester) async {
    repository.menu = milkMenu;
    await pump(tester);
    await tap(tester, 'group_menu_milk');
    await tap(tester, 'delete');
    await tap(tester, 'confirm_button');
    expect(repository.menu, sampleMenu);
  });

  testWidgets('a menu that starts with options can be in any currency', (
    tester,
  ) async {
    repository.menu = MenuDto(categories: const []);
    await pump(tester);
    await tap(tester, 'add_group_button');
    await type(tester, 'name_en', 'Size');
    await type(tester, 'option_0_name_en', 'Small');
    await type(tester, 'option_1_name_en', 'Large');
    await type(tester, 'option_1_price', '200');
    await type(tester, 'currency', 'jpy');
    await tap(tester, 'save_button');
    expect(repository.menu.currencyCode, 'JPY');
  });

  testWidgets('can retry, and says when a refresh fails', (tester) async {
    repository.errors.add(offline);
    await pump(tester);
    await tap(tester, 'retry_button');
    expect(find.text('House lager'), findsOneWidget);
    repository.errors.add(offline);
    await tap(tester, 'refresh_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
    expect(find.text('House lager'), findsOneWidget);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    repository.menu = milkMenu;
    await pump(tester);
    expect(find.text('Hišno pivo'), findsOneWidget);
    expect(find.text('Izbira: 1'), findsOneWidget);
    await tap(tester, 'item_menu_lager');
    await tap(tester, 'edit');
    expect(find.text('3,80'), findsOneWidget);
    expect(find.text('Ime v nemščini'), findsOneWidget);
    expect(find.text('Dodaj italijanščino'), findsOneWidget);
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
    (Brightness.dark, 0xFF6B2D5C, Size(320, 568)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        // High enough to cut off nothing, or half a chip counts as too small.
        await tester.binding.setSurfaceSize(Size(size.width, 3000));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await tester.binding.setSurfaceSize(size);
        await tester.pumpAndSettle();
      }

      repository.menu = milkMenu;
      await pump(tester, brightness: brightness, seed: seed, size: size);
      await check();
      await tap(tester, 'item_menu_lemonade');
      await check();
      await tap(tester, 'edit');
      await type(tester, 'name_en', '');
      await tap(tester, 'save_button'); // Shows an error.
      await check();
      await tap(tester, 'cancel_button');
      await tap(tester, 'item_menu_lemonade');
      await tap(tester, 'delete');
      await check();
      await tap(tester, 'cancel_button');
      await tap(tester, 'category_menu_drinks');
      await tap(tester, 'edit');
      await tap(tester, 'add_hours_button');
      await tap(tester, 'hours_0_day_friday');
      await tap(tester, 'save_button'); // Shows an error.
      await check();
      await tap(tester, 'cancel_button');
      await tap(tester, 'group_menu_milk');
      await tap(tester, 'edit');
      await check();
      await type(tester, 'option_1_price', '');
      await tap(tester, 'save_button'); // Shows an error.
      await check();
      semantics.dispose();
    });
  }
}
