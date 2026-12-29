import 'dart:convert';

import 'package:realm_llm/realm_llm.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Says to a language model why there is no result, so that it can try again.
class const AssistantLookupException(final String message)
    implements Exception {
  @override
  String toString() => 'AssistantLookupException: $message';
}

/// What a language model can look up about the venue: a fixed set of questions,
/// which the usual queries of the server answer. The model only picks one, and
/// never writes a query.
///
/// Staff get to know only what their role sees in the staff app. All of it goes
/// to the service that runs the model, so nothing here is about a person: no
/// names of staff, no email addresses, and no notes of guests.
class const AssistantLookups({
  required final Future<MenuDto> Function() _menu,
  required final Future<StockListDto> Function() _stock,
  required final Future<RecipesDto> Function() _recipes,
  required final Future<OpenBillsDto> Function() _bills,
  required final Future<TableCallListDto> Function() _calls,
  required final Future<SalesStatisticsDto> Function(
    SalesStatisticsRequest request,
  )
  _sales,
}) {
  /// The most characters in a result.
  static const maxLength = 60000;

  static const _nothing = {'type': 'object', 'properties': <String, Object?>{}};

  static const _forAll = [
    LlmTool(
      name: 'look_up_menu',
      description:
          'Lists all items on the menu, one per line: id, names by language, '
          'description, category, who makes it (bar or kitchen), price, '
          'allergens, whether it is available or sold out, and what guests '
          'can choose for it. An option adds its price and its allergens to '
          'those of the item.',
      inputSchema: _nothing,
    ),
    LlmTool(
      name: 'look_up_stock',
      description:
          'Lists what the venue counts, one per line: id, name, how many '
          'pieces or full containers there are, what is left in the open '
          'container, at how many staff should get more, and whether that is '
          'now.',
      inputSchema: _nothing,
    ),
    LlmTool(
      name: 'look_up_recipes',
      description:
          'Without recipe_id, lists the ids and names of all recipes. With it, '
          'gives the ingredients and steps of one.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'recipe_id': {'type': 'string'},
        },
      },
    ),
    LlmTool(
      name: 'look_up_open_tables',
      description:
          'Lists every table with an open bill, and every takeaway order that '
          'is not paid: what was ordered and with which choices, how far each '
          'order is, the total and what is left to pay. Nobody may take '
          'money for a bill while guest_is_paying_online, or the guest pays '
          'twice. Then the tables that call for a waiter or the bill.',
      inputSchema: _nothing,
    ),
  ];

  static const _forAdmins = [
    LlmTool(
      name: 'look_up_sales',
      description:
          'Gives what guests ordered from first_day to last_day, at most '
          '${SalesStatisticsRequest.maxDays} days, paid or not, without '
          'cancelled orders: one line for each day, one for each hour with '
          'all days added up, and the best items by amount (at most 20, so '
          'one that is missing can still have sold). Then what was paid, by '
          'how, without taking off what was given back, which has its own '
          'lines. A day starts at ${LocalClockDto.dayStartHour}:00, so the '
          'hours after midnight belong to the day before.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'first_day': {'type': 'string', 'description': 'such as 2030-01-31'},
          'last_day': {'type': 'string', 'description': 'can be the same day'},
        },
        'required': ['first_day', 'last_day'],
      },
    ),
  ];

  /// What [isAdmin] or any other staff member can ask for.
  static List<LlmTool> tools({required bool isAdmin}) => [
    ..._forAll,
    if (isAdmin) ..._forAdmins,
  ];

  /// Answers [call] as text for the model. Days and times are
  /// those of [clock]. Throws an [AssistantLookupException] if there is
  /// no answer.
  Future<String> run(
    LlmToolCall call, {
    required bool isAdmin,
    required LocalClockDto clock,
  }) async {
    // Also for a model that asks for more than it was offered.
    if (!tools(isAdmin: isAdmin).any((tool) => tool.name == call.name)) {
      throw AssistantLookupException('There is no tool ${call.name}.');
    }
    final input = call.input;
    if (input == null) {
      throw const AssistantLookupException('The input is not valid JSON.');
    }
    return _lines(switch (call.name) {
      'look_up_menu' => _describeMenu(await _menu()),
      'look_up_stock' => _describeStock(await _stock()),
      'look_up_recipes' => _describeRecipes(
        await _recipes(),
        input['recipe_id'],
      ),
      'look_up_open_tables' => _describeTables(
        await _bills(),
        await _calls(),
        clock.utcOffset,
      ),
      'look_up_sales' => _describeSales(
        await _sales(_days(input, clock)),
        input,
      ),
      _ => throw StateError('Not answered: ${call.name}'),
    });
  }

  static Iterable<Object?> _describeMenu(MenuDto menu) => [
    for (final category in menu.categories)
      for (final item in category.items)
        {
          'id': item.id,
          'names': item.name.toJson(),
          'description': ?item.description?.resolve('en'),
          'category': category.name.resolve('en'),
          'made_by': category.station.name,
          if (category.hours.isNotEmpty)
            'guests_can_order': [
              for (final hours in category.hours) hours.toJson(),
            ],
          'price': _amount(item.price),
          'allergens': [for (final allergen in item.allergens) allergen.name],
          'is_available': item.isAvailable,
          if (item.optionGroupIds.isNotEmpty)
            'choices': [
              for (final group in menu.groupsOf(item))
                {
                  'name': group.name.resolve('en'),
                  'pick': '${group.min} to ${group.max}',
                  'options': [
                    for (final option in group.options)
                      {
                        'name': option.name.resolve('en'),
                        'adds': _amount(option.price),
                        'allergens': [
                          for (final allergen in option.allergens)
                            allergen.name,
                        ],
                        'is_available': option.isAvailable,
                      },
                  ],
                },
            ],
        },
  ];

  static Iterable<Object?> _describeStock(StockListDto stock) => [
    for (final item in stock.items)
      {
        'id': item.id,
        'name': item.name,
        if (item.containerMl case final size?) ...{
          'full_containers': item.level.inStock,
          'container_ml': size,
          'left_in_open_container_ml': item.level.openMl,
        } else
          'pieces': item.level.inStock,
        'get_more_at': item.lowAt,
        'is_low': item.isLow,
      },
  ];

  static Iterable<Object?> _describeRecipes(RecipesDto recipes, Object? id) {
    if (id == null) {
      return [
        for (final recipe in recipes.recipes)
          {'recipe_id': recipe.id, 'name': recipe.name},
      ];
    }
    for (final recipe in recipes.recipes) {
      if (recipe.id == id) {
        return [
          {
            'name': recipe.name,
            'makes': ?recipe.makes,
            'ingredients': recipe.ingredients,
            'steps': recipe.steps,
          },
        ];
      }
    }
    throw const AssistantLookupException('No recipe has this id.');
  }

  // Field by field: an order also has the note of a guest.
  static Iterable<Object?> _describeTables(
    OpenBillsDto bills,
    TableCallListDto calls,
    Duration utcOffset,
  ) => [
    for (final bill in bills.bills)
      {
        ..._table(bill.table.table),
        'since': _time(bill.openedAt, utcOffset),
        'total': _amount(bill.total),
        'left_to_pay': _amount(bill.due),
        if (bill.isPayingOnline) 'guest_is_paying_online': true,
        'orders': [
          for (final order in bill.orders)
            {
              'number': order.number,
              'at': _time(order.placedAt, utcOffset),
              'status': order.status.name,
              'items': [
                for (final line in order.lines)
                  [
                    '${line.quantity} x ${line.name.resolve('en')}',
                    for (final option in line.options) option.resolve('en'),
                  ].join(', '),
              ],
            },
        ],
      },
    for (final call in calls.calls)
      {
        ..._table(call.table),
        'calls_for': call.kind.name,
        'since': _time(call.calledAt, utcOffset),
      },
  ];

  /// The name of a guest stays here. Staff know the order by its number.
  static Map<String, Object?> _table(GuestTableDto table) => table.isTakeaway
      ? const {'takeaway': true}
      : {'table': table.name, 'zone': ?table.zone};

  static Iterable<Object?> _describeSales(
    SalesStatisticsDto sales,
    Map<String, Object?> input,
  ) sync* {
    final first = _day(input['first_day']);
    for (final sold in sales.currencies) {
      String amount(int minorUnits) => _amount(
        Money(minorUnits: minorUnits, currencyCode: sold.currencyCode),
      );
      for (final (index, day) in sold.days.indexed) {
        yield {
          'day': _date(first.add(Duration(days: index))),
          'sold': amount(day.amount),
          'orders': day.orders,
        };
      }
      for (final (index, hour) in sold.hours.indexed) {
        if (hour.orders > 0) {
          yield {
            'hour_from': '${(LocalClockDto.dayStartHour + index) % 24}:00',
            'days_added_up': sold.days.length,
            'sold': amount(hour.amount),
            'orders': hour.orders,
          };
        }
      }
      for (final item in sold.items) {
        yield {
          'item': item.name.resolve('en'),
          'quantity': item.quantity,
          'sold': amount(item.amount),
        };
      }
      for (final MapEntry(:key, :value) in sold.payments.entries) {
        yield {'paid_by': key.name, 'amount': amount(value)};
      }
      for (final MapEntry(:key, :value) in sold.refunds.entries) {
        yield {'given_back_by': key.name, 'amount': amount(value)};
      }
    }
  }

  static SalesStatisticsRequest _days(
    Map<String, Object?> input,
    LocalClockDto clock,
  ) {
    final first = _day(input['first_day']);
    final count = _day(input['last_day']).difference(first).inDays + 1;
    if (count < 1 || count > SalesStatisticsRequest.maxDays) {
      throw const AssistantLookupException(
        'Ask for 1 to ${SalesStatisticsRequest.maxDays} days, first day first.',
      );
    }
    return SalesStatisticsRequest([
      for (var i = 0; i <= count; i++)
        clock.startOf(first.add(Duration(days: i))) ??
            (throw AssistantLookupException(
              'The first day that you can ask for is '
              '${_date(clock.dayOffsets.keys.first)}.',
            )),
    ]);
  }

  /// A date such as `2030-01-31`, as midnight UTC.
  static DateTime _day(Object? text) {
    final day = text is String && text.length == 10
        ? DateTime.tryParse('${text}T00:00:00Z')
        : null;
    // It takes February 31 as March 3.
    return day != null && _date(day) == text
        ? day
        : throw const AssistantLookupException(
            'Write days such as 2030-01-31.',
          );
  }

  static String _date(DateTime day) => day.toIso8601String().substring(0, 10);

  static String _time(DateTime time, Duration utcOffset) =>
      time.toUtc().add(utcOffset).toIso8601String().substring(0, 16);

  static String _amount(Money money) =>
      '${money.decimalText} ${money.currencyCode}';

  /// One line of JSON for each of [things], as many as fit.
  static String _lines(Iterable<Object?> things) {
    final text = StringBuffer();
    for (final thing in things) {
      final line = jsonEncode(thing);
      if (text.length + line.length > maxLength) {
        text.writeln('There is more, which does not fit here.');
        break;
      }
      text.writeln(line);
    }
    return text.isEmpty ? 'There is nothing.' : text.toString().trimRight();
  }
}
