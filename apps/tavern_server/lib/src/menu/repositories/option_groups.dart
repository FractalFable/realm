import 'package:postgres/postgres.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Reads what guests can choose about items, in the order in which admins see
/// it.
Future<List<OptionGroupDto>> readOptionGroups(Session session) async {
  final rows = await session.execute('''
SELECT g.id::text, g.name, g.min_choices, g.max_choices,
  o.id::text, o.name, o.price_minor_units, o.currency_code, o.allergens,
  o.is_available
FROM menu_option_groups g JOIN menu_options o ON o.group_id = g.id
ORDER BY g.position, g.id, o.position, o.id''');
  final byGroup = <String, List<ResultRow>>{};
  for (final row in rows) {
    (byGroup[row.first! as String] ??= []).add(row);
  }
  return [
    for (final MapEntry(key: id, value: rows) in byGroup.entries)
      OptionGroupDto(
        id: id,
        name: _text(rows.first[1]),
        min: rows.first[2]! as int,
        max: rows.first[3]! as int,
        options: [
          for (final row in rows)
            MenuOptionDto(
              id: row[4]! as String,
              name: _text(row[5]),
              price: Money(
                minorUnits: row[6]! as int,
                currencyCode: row[7]! as String,
              ),
              allergens: {
                for (final name in row[8]! as List<Object?>)
                  Allergen.fromName(name! as String),
              },
              isAvailable: row[9]! as bool,
            ),
        ],
      ),
  ];
}

/// The ids of the groups of each item that has any, in the order in which
/// guests see them.
Future<Map<String, List<String>>> readItemGroups(Session session) async {
  final rows = await session.execute('''
SELECT item_id::text, group_id::text FROM menu_item_option_groups
ORDER BY item_id, position, group_id''');
  final groups = <String, List<String>>{};
  for (final row in rows) {
    (groups[row[0]! as String] ??= []).add(row[1]! as String);
  }
  return groups;
}

/// Stores the [options] of a group that has none yet.
Future<void> insertOptions(
  TxSession tx,
  String groupId,
  List<MenuOptionDto> options,
) async {
  for (final (position, option) in options.indexed) {
    await tx.execute(
      Sql.named('''
INSERT INTO menu_options (id, group_id, position, name, price_minor_units,
  currency_code, allergens, is_available)
VALUES (@id, @group, @position, @name:jsonb, @price:int8, @currency,
  @allergens:_text, @isAvailable)'''),
      parameters: {
        'id': option.id,
        'group': groupId,
        'position': position,
        'name': option.name.toJson(),
        'price': option.price.minorUnits,
        'currency': option.price.currencyCode,
        'allergens': [for (final a in option.allergens) a.name],
        'isAvailable': option.isAvailable,
      },
    );
  }
}

/// Lets guests choose from the groups with [groupIds] about an item that has no
/// groups yet. Ids of groups that are gone are left out.
Future<void> insertItemGroups(
  TxSession tx,
  String itemId,
  List<String> groupIds,
) => tx.execute(
  Sql.named('''
INSERT INTO menu_item_option_groups (item_id, group_id, position)
SELECT @item, wanted.id, wanted.position
FROM unnest(@groups:_text) WITH ORDINALITY AS wanted (id, position)
JOIN menu_option_groups g ON g.id = wanted.id'''),
  parameters: {'item': itemId, 'groups': groupIds},
);

LocalizedText _text(Object? json) =>
    LocalizedText.fromJson(json! as Map<String, Object?>);
