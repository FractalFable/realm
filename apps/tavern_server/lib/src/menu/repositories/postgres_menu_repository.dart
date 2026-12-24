import 'package:postgres/postgres.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'menu_repository.dart';

/// Keeps the menu in Postgres.
///
/// Postgres does not keep the order of languages within a text. That matters
/// only for text without English, where [LocalizedText.resolve] falls back to
/// the first language.
final class PostgresMenuRepository(final Pool<void> _database)
    implements MenuRepository {
  @override
  Future<MenuDto> load() async {
    // One statement, so a menu that is being replaced is never half read.
    final rows = await _database.execute('''
SELECT c.id AS category_id, c.name AS category_name,
  c.station,
  i.id, i.name, i.description, i.price_minor_units, i.currency_code,
  i.allergens, i.is_available
FROM menu_categories c
LEFT JOIN menu_items i ON i.category_id = c.id
ORDER BY c.position, c.id, i.position, i.id''');
    final categories = <String, (LocalizedText, PrepStation)>{};
    final items = <String, List<MenuItemDto>>{};
    for (final row in rows) {
      final columns = row.toColumnMap();
      final categoryId = columns['category_id']! as String;
      categories[categoryId] ??= (
        _text(columns['category_name']),
        .fromName(columns['station']! as String),
      );
      final inCategory = items[categoryId] ??= [];
      if (columns['id'] != null) {
        inCategory.add(_item(columns));
      }
    }
    return MenuDto(
      categories: [
        for (final MapEntry(key: id, value: (name, station))
            in categories.entries)
          MenuCategoryDto(
            id: id,
            name: name,
            station: station,
            items: items[id]!,
          ),
      ],
    );
  }

  /// Replaces the whole menu with [menu], or changes nothing if that fails.
  Future<void> replace(MenuDto menu) => _database.runTx((tx) async {
    // Guests can still read the old menu while a second import waits here.
    await tx.execute('LOCK TABLE menu_categories IN SHARE ROW EXCLUSIVE MODE');
    await tx.execute('DELETE FROM menu_items');
    await tx.execute('DELETE FROM menu_categories');
    await tx.execute('DELETE FROM menu_currency');
    // The new menu says itself what is sold out.
    await tx.execute(
      'UPDATE stock_uses SET made_sold_out = false WHERE made_sold_out',
    );
    final items = menu.categories.expand((category) => category.items);
    if (items.firstOrNull case final item?) {
      await tx.execute(
        Sql.named('INSERT INTO menu_currency (code) VALUES (@code)'),
        parameters: {'code': item.price.currencyCode},
      );
    }
    for (final (position, category) in menu.categories.indexed) {
      await tx.execute(
        Sql.named('''
INSERT INTO menu_categories (id, position, name, station)
VALUES (@id, @position, @name:jsonb, @station:text)'''),
        parameters: {
          'id': category.id,
          'position': position,
          'name': category.name.toJson(),
          'station': category.station.name,
        },
      );
      for (final (position, item) in category.items.indexed) {
        await tx.execute(
          Sql.named('''
INSERT INTO menu_items (id, category_id, position, name, description,
  price_minor_units, currency_code, allergens, is_available)
VALUES (@id, @categoryId, @position, @name:jsonb, @description:jsonb,
  @price:int8, @currency, @allergens:_text, @isAvailable)'''),
          parameters: {
            'id': item.id,
            'categoryId': category.id,
            'position': position,
            'name': item.name.toJson(),
            'description': item.description?.toJson(),
            'price': item.price.minorUnits,
            'currency': item.price.currencyCode,
            'allergens': [for (final a in item.allergens) a.name],
            'isAvailable': item.isAvailable,
          },
        );
      }
    }
  });
}

MenuItemDto _item(Map<String, Object?> columns) => MenuItemDto(
  id: columns['id']! as String,
  name: _text(columns['name']),
  description: switch (columns['description']) {
    null => null,
    final text => _text(text),
  },
  price: Money(
    minorUnits: columns['price_minor_units']! as int,
    currencyCode: columns['currency_code']! as String,
  ),
  allergens: {
    for (final name in columns['allergens']! as List<Object?>)
      Allergen.fromName(name! as String),
  },
  isAvailable: columns['is_available']! as bool,
);

LocalizedText _text(Object? json) =>
    LocalizedText.fromJson(json! as Map<String, Object?>);
