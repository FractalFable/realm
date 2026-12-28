import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_llm/realm_llm.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

Matcher _refuses(String why) => throwsA(
  isA<AssistantLookupException>().having(
    (e) => e.message,
    'why',
    contains(why),
  ),
);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late AssistantLookups lookups;
  late List<SalesStatisticsRequest> asked;
  // The clocks go back during the night to October 27, 2030.
  final clock = LocalClockDto(
    utcOffset: const Duration(hours: 2),
    dayOffsets: {
      DateTime.utc(2025): const Duration(hours: 2),
      DateTime.utc(2030, 10, 27): const Duration(hours: 1),
    },
  );
  setUp(() async {
    venue = await openVenue(postgres);
    asked = [];
    final database = venue.database;
    lookups = AssistantLookups(
      menu: database.menu.load,
      stock: database.stock.load,
      recipes: database.recipes.load,
      bills: database.bills.open,
      calls: database.calls.open,
      sales: (request) {
        asked.add(request);
        return database.statistics.sales(request);
      },
    );
  });

  Future<String> text(
    String name, {
    Map<String, Object?>? input = const {},
    bool isAdmin = false,
  }) => lookups.run(
    LlmToolCall(id: '1', name: name, input: input),
    isAdmin: isAdmin,
    clock: clock,
  );

  List<Map<String, Object?>> decode(String text) => [
    for (final line in const LineSplitter().convert(text))
      jsonDecode(line) as Map<String, Object?>,
  ];

  /// Places an order for 2 of the first item, with a note, and calls a waiter.
  Future<(MenuItemDto, OrderToken)> order() async {
    final token = OrderToken.random();
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '7', zone: 'Garden'),
    );
    final table = (await venue.boss.call(
      getTables,
      const EmptyPayload(),
    )).valueOrNull!.tables.single;
    final menu = await venue.guest.call(getMenu, const EmptyPayload());
    final item = menu.valueOrNull!.categories.first.items.first;
    final placed = await venue.guest.call(
      placeOrder,
      PlaceOrderRequest(
        tableCode: table.code,
        token: token,
        items: [OrderItemRequest(itemId: item.id, quantity: 2)],
        expectedTotal: Money(
          minorUnits: item.price.minorUnits * 2,
          currencyCode: item.price.currencyCode,
        ),
        note: 'For Maja, who is allergic',
      ),
    );
    expect(placed.isOk, isTrue);
    await venue.guest.call(
      callStaff,
      CallStaffRequest(tableCode: table.code, kind: .bill),
    );
    return (item, token);
  }

  test('lists the menu', () async {
    final items = decode(await text('look_up_menu'));
    final menu = await venue.guest.call(getMenu, const EmptyPayload());
    final expected = [
      for (final category in menu.valueOrNull!.categories) ...category.items,
    ];
    expect(
      [for (final item in items) item['id']],
      [for (final item in expected) item.id],
    );
    expect(items.first['names'], expected.first.name.toJson());
    expect(
      items.first['price'],
      '${expected.first.price.decimalText} ${expected.first.price.currencyCode}',
    );
  });

  test('lists the stock', () async {
    expect(await text('look_up_stock'), 'There is nothing.');
    for (final (name, containerMl) in [('Lager', 50000), ('Cola', null)]) {
      final saved = await venue.boss.call(
        saveStockItem,
        SaveStockItemRequest(
          id: null,
          name: name,
          containerMl: containerMl,
          lowAt: 1,
          uses: const [],
        ),
      );
      expect(saved.isOk, isTrue);
    }
    final [cola, lager] = decode(await text('look_up_stock'));
    expect(cola, containsPair('pieces', 0));
    expect(cola, containsPair('is_low', true));
    expect(lager, containsPair('full_containers', 0));
    expect(lager, containsPair('container_ml', 50000));
  });

  test('lists recipes by name, and gives one in full', () async {
    await venue.boss.call(
      saveRecipe,
      const SaveRecipeRequest(
        id: null,
        name: 'Soup',
        itemId: null,
        makes: '4 portions',
        ingredients: ['1 l water'],
        steps: ['Boil it.'],
      ),
    );
    final [soup] = decode(await text('look_up_recipes'));
    expect(soup.keys, ['recipe_id', 'name']);
    final [full] = decode(
      await text('look_up_recipes', input: {'recipe_id': soup['recipe_id']}),
    );
    expect(full, {
      'name': 'Soup',
      'makes': '4 portions',
      'ingredients': ['1 l water'],
      'steps': ['Boil it.'],
    });
    await expectLater(
      text('look_up_recipes', input: {'recipe_id': 5}),
      _refuses('No recipe'),
    );
  });

  test('lists open tables, without what a guest wrote', () async {
    final (item, _) = await order();
    final pool = Pool<void>.withUrl(venue.databaseUrl);
    addTearDown(pool.close);
    await pool.execute('''
UPDATE order_lines SET options = '[
  {"id": "large", "name": {"en": "Large"}, "priceMinorUnits": 0},
  {"id": "cold", "name": {"en": "Cold"}, "priceMinorUnits": 0}]'
''');
    final answer = await text('look_up_open_tables');
    expect(answer, isNot(contains('Maja')));
    final [bill, call] = decode(answer);
    expect(bill, containsPair('table', '7'));
    expect(bill, containsPair('zone', 'Garden'));
    expect(bill['total'], bill['left_to_pay']);
    final [placed as Map<String, Object?>] = bill['orders']! as List<Object?>;
    expect(placed['items'], ['2 x ${item.name.resolve('en')}, Large, Cold']);
    expect(call, containsPair('calls_for', 'bill'));
    // The clock of the venue, and not UTC.
    final at = DateTime.parse('${placed['at']}Z');
    expect(
      at.difference(DateTime.timestamp()),
      greaterThan(const Duration(minutes: 110)),
    );
  });

  test('keeps the name of a guest who collects an order', () async {
    await order();
    final OpenBillsDto(bills: [bill]) = await venue.database.bills.open();
    const maja = GuestTableDto(name: 'Maja', zone: null, isTakeaway: true);
    final json = bill.toJson()
      ..['table'] = BillTableDto(id: bill.id, table: maja).toJson();
    lookups = AssistantLookups(
      menu: venue.database.menu.load,
      stock: venue.database.stock.load,
      recipes: venue.database.recipes.load,
      bills: () async =>
          OpenBillsDto(bills: [BillDto.fromJson(json)], tables: const []),
      calls: () async => TableCallListDto(const []),
      sales: venue.database.statistics.sales,
    );
    final answer = await text('look_up_open_tables');
    expect(answer, isNot(contains('Maja')));
    final [line] = decode(answer);
    expect(line['takeaway'], isTrue);
    expect(line, isNot(contains('table')));
    expect(line['orders'], [containsPair('number', bill.orders.single.number)]);
  });

  test('keeps the name of a guest whose order is stored', () async {
    final menu = await venue.guest.call(getMenu, const EmptyPayload());
    final item = menu.valueOrNull!.categories.first.items.first;
    final placed = await venue.guest.call(
      placeOrder,
      PlaceOrderRequest(
        pickupName: 'Maja',
        token: .random(),
        items: [OrderItemRequest(itemId: item.id, quantity: 1)],
        expectedTotal: item.price,
        note: null,
      ),
    );
    expect(placed.isOk, isTrue);
    final answer = await text('look_up_open_tables');
    expect(answer, isNot(contains('Maja')));
    expect(decode(answer).single['takeaway'], isTrue);
  });

  test('says what is paid, given back, and being paid online', () async {
    final (item, token) = await order();
    final pool = Pool<void>.withUrl(venue.databaseUrl);
    addTearDown(pool.close);
    final currency = item.price.currencyCode;
    Money money(int minorUnits) =>
        Money(minorUnits: minorUnits, currencyCode: currency);
    String amount(int minorUnits) =>
        '${money(minorUnits).decimalText} $currency';
    final total = item.price.minorUnits * 2;

    final bills = await venue.waiter.call(getOpenBills, const EmptyPayload());
    final paid = await venue.waiter.call(
      recordPayment,
      RecordPaymentRequest(
        key: .random(),
        billId: bills.valueOrNull!.bills.single.id,
        method: .cash,
        amount: money(100),
      ),
    );
    expect(paid.isOk, isTrue);
    await pool.execute('''
INSERT INTO payment_events (key, bill_id, method, amount_minor_units,
  account_id, kind, payment_id, reason)
SELECT left(translate(gen_random_uuid()::text, '-', ''), 22), bill_id, 'card',
  -30, account_id, 'refund', id, 'Cold'
FROM payment_events''');

    var [bill, _] = decode(await text('look_up_open_tables'));
    expect(bill['total'], amount(total));
    expect(bill['left_to_pay'], amount(total - 100));
    expect(bill.keys, isNot(contains('guest_is_paying_online')));
    final started = await OnlinePaymentRepository(pool)
        .start([hashSecretToken(token.value)], money(total - 100));
    expect(started.isOk, isTrue);
    [bill, _] = decode(await text('look_up_open_tables'));
    expect(bill['guest_is_paying_online'], isTrue);

    final today = DateTime.timestamp()
        .add(const Duration(hours: 2 - LocalClockDto.dayStartHour))
        .toIso8601String()
        .substring(0, 10);
    final sales = decode(
      await text(
        'look_up_sales',
        input: {'first_day': today, 'last_day': today},
        isAdmin: true,
      ),
    );
    expect(sales.skip(3), [
      {'paid_by': 'cash', 'amount': amount(100)},
      {'given_back_by': 'card', 'amount': amount(30)},
    ]);
  });

  test('tells only admins what was sold', () async {
    final (item, _) = await order();
    final now = DateTime.timestamp().add(
      const Duration(hours: 2 - LocalClockDto.dayStartHour),
    );
    final today = now.toIso8601String().substring(0, 10);
    final input = {'first_day': today, 'last_day': today};

    expect(
      AssistantLookups.tools(isAdmin: false).map((tool) => tool.name),
      isNot(contains('look_up_sales')),
    );
    await expectLater(
      text('look_up_sales', input: input),
      _refuses('no tool look_up_sales'),
    );
    expect(asked, isEmpty);

    final total = Money(
      minorUnits: item.price.minorUnits * 2,
      currencyCode: item.price.currencyCode,
    );
    final sold = '${total.decimalText} ${total.currencyCode}';
    final [day, hour, best] = decode(
      await text('look_up_sales', input: input, isAdmin: true),
    );
    expect(day, {'day': today, 'sold': sold, 'orders': 1});
    expect(hour, containsPair('sold', sold));
    expect(hour, containsPair('days_added_up', 1));
    expect(best, {
      'item': item.name.resolve('en'),
      'quantity': 2,
      'sold': sold,
    });
  });

  test('a day of sales starts at 5 on the clock of that day', () async {
    Future<void> ask(String first, String last) => text(
      'look_up_sales',
      input: {'first_day': first, 'last_day': last},
      isAdmin: true,
    );
    await ask('2030-02-28', '2030-03-01');
    await ask('2030-10-26', '2030-10-27');
    expect(asked.first.dayStarts, [
      DateTime.utc(2030, 2, 28, 3),
      DateTime.utc(2030, 3, 1, 3),
      DateTime.utc(2030, 3, 2, 3),
    ]);
    expect(asked.last.dayStarts, [
      DateTime.utc(2030, 10, 26, 3),
      DateTime.utc(2030, 10, 27, 4),
      DateTime.utc(2030, 10, 28, 4),
    ]);
    await expectLater(
      ask('2024-12-31', '2025-01-01'),
      _refuses('ask for is 2025-01-01'),
    );
  });

  test('says what is wrong with a question', () async {
    for (final (first, last, why) in [
      ('2030-02-30', '2030-03-01', 'Write days'),
      ('yesterday', '2030-03-01', 'Write days'),
      (20300101, '2030-03-01', 'Write days'),
      ('2030-03-01', null, 'Write days'),
      ('2030-03-02', '2030-03-01', '1 to 31 days'),
      ('2030-03-01', '2030-04-01', '1 to 31 days'),
    ]) {
      await expectLater(
        text(
          'look_up_sales',
          input: {'first_day': first, 'last_day': last},
          isAdmin: true,
        ),
        _refuses(why),
      );
    }
    expect(asked, isEmpty);
    await expectLater(text('look_up_menu', input: null), _refuses('JSON'));
    await expectLater(text('delete_menu'), _refuses('no tool delete_menu'));
  });

  test('tells which allergens an option brings along', () async {
    final menu = await venue.database.menu.load();
    final [first, ...others] = menu.categories;
    final group = OptionGroupDto(
      id: 'milk',
      name: LocalizedText(const {'en': 'Which milk?'}),
      min: 1,
      max: 1,
      options: [
        MenuOptionDto(
          id: 'oat',
          name: LocalizedText(const {'en': 'Oat milk'}),
          price: Money(minorUnits: 50, currencyCode: menu.currencyCode!),
          allergens: const {.gluten},
          isAvailable: false,
        ),
      ],
    );
    final withOptions = menu.copyWith(
      optionGroups: [group],
      categories: [
        first.copyWith(
          items: [
            first.items.first.copyWith(optionGroupIds: ['milk']),
            ...first.items.skip(1),
          ],
        ),
        ...others,
      ],
    );
    lookups = AssistantLookups(
      menu: () async => withOptions,
      stock: venue.database.stock.load,
      recipes: venue.database.recipes.load,
      bills: venue.database.bills.open,
      calls: venue.database.calls.open,
      sales: venue.database.statistics.sales,
    );
    final [item, next, ...] = decode(await text('look_up_menu'));
    expect(item['choices'], [
      {
        'name': 'Which milk?',
        'pick': '1 to 1',
        'options': [
          {
            'name': 'Oat milk',
            'adds': '0.50 ${menu.currencyCode}',
            'allergens': ['gluten'],
            'is_available': false,
          },
        ],
      },
    ]);
    expect(next.keys, isNot(contains('choices')));
  });

  test('every tool has an answer, and none is too long', () async {
    for (final tool in AssistantLookups.tools(isAdmin: true)) {
      const input = {'first_day': '2030-01-01', 'last_day': '2030-01-01'};
      expect(await text(tool.name, input: input, isAdmin: true), isNotEmpty);
    }
    final item = StockItemDto(
      id: 'x' * 1000,
      name: 'Lager',
      containerMl: null,
      level: const StockLevel(inStock: 1),
      lowAt: 1,
      uses: const [],
    );
    lookups = AssistantLookups(
      menu: venue.database.menu.load,
      stock: () async => StockListDto(List.filled(100, item)),
      recipes: venue.database.recipes.load,
      bills: venue.database.bills.open,
      calls: venue.database.calls.open,
      sales: venue.database.statistics.sales,
    );
    final answer = await text('look_up_stock');
    expect(answer.length, lessThan(AssistantLookups.maxLength + 100));
    expect(answer, endsWith('There is more, which does not fit here.'));
  });
}
