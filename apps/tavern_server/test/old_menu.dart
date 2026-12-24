import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';

/// Puts the example menu into a database that has only the first migrations, in
/// plain SQL, because the program of today needs all of them. Returns the menu
/// as it has to look after the others.
Future<MenuDto> insertOldMenu(String databaseUrl) async {
  final menu = readMenuFile(File('example/menu.json'));
  final pool = openDatabase(databaseUrl);
  try {
    await pool.execute("INSERT INTO menu_currency (code) VALUES ('EUR')");
    for (final (position, category) in menu.categories.indexed) {
      await pool.execute(
        Sql.named(
          'INSERT INTO menu_categories (id, position, name) '
          'VALUES (@id, @position, @name:jsonb)',
        ),
        parameters: {
          'id': category.id,
          'position': position,
          'name': category.name.toJson(),
        },
      );
      for (final (position, item) in category.items.indexed) {
        await pool.execute(
          Sql.named('''
INSERT INTO menu_items (id, category_id, position, name, description,
  price_minor_units, currency_code, allergens, is_available)
VALUES (@id, @category, @position, @name:jsonb, @description:jsonb,
  @price:int8, 'EUR', @allergens:_text, @isAvailable)'''),
          parameters: {
            'id': item.id,
            'category': category.id,
            'position': position,
            'name': item.name.toJson(),
            'description': item.description?.toJson(),
            'price': item.price.minorUnits,
            'allergens': [for (final a in item.allergens) a.name],
            'isAvailable': item.isAvailable,
          },
        );
      }
    }
  } finally {
    await pool.close();
  }
  return MenuDto(
    categories: [
      for (final category in menu.categories) category.copyWith(station: .bar),
    ],
  );
}
