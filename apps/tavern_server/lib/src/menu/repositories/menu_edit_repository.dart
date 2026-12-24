import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Makes single changes to the menu in Postgres.
///
/// If two people change the same thing, the last one wins.
final class MenuEditRepository(final Pool<void> _database) {
  /// Marks an item as sold out or available.
  Future<ApiResult<void>> setAvailability(String id, {required bool value}) =>
      _edit((tx) async {
        final result = await _changeOne(
          tx,
          'UPDATE menu_items SET is_available = @value WHERE id = @id',
          {'id': id, 'value': value},
        );
        // From now on it is as this person says, and not as the stock says.
        await tx.execute(
          Sql.named(
            'UPDATE stock_uses SET made_sold_out = false WHERE item_id = @id',
          ),
          parameters: {'id': id},
        );
        return result;
      });

  /// Adds or changes an item.
  Future<ApiResult<void>> saveItem(SaveMenuItemRequest item) =>
      _edit((tx) async {
        final category = await tx.execute(
          Sql.named('SELECT 1 FROM menu_categories WHERE id = @id'),
          parameters: {'id': item.categoryId},
        );
        if (category.isEmpty) {
          return Err(_notFound);
        }
        final currency = item.price.currencyCode;
        // Until something has a price, any currency will do.
        await tx.execute(
          'DELETE FROM menu_currency '
          'WHERE NOT EXISTS (SELECT 1 FROM menu_items) '
          'AND NOT EXISTS (SELECT 1 FROM menu_options)',
        );
        await tx.execute(
          Sql.named(
            'INSERT INTO menu_currency (code) VALUES (@code) '
            'ON CONFLICT DO NOTHING',
          ),
          parameters: {'code': currency},
        );
        final rows = await tx.execute('SELECT code FROM menu_currency');
        if (rows.single.single != currency) {
          return Err(_otherCurrency);
        }
        final values = {
          'categoryId': item.categoryId,
          'name': item.name.toJson(),
          'description': item.description?.toJson(),
          'price': item.price.minorUnits,
          'currency': currency,
          'allergens': [for (final a in item.allergens) a.name],
        };
        const end =
            '(SELECT coalesce(max(position) + 1, 0) FROM menu_items '
            'WHERE category_id = @categoryId:text)';
        if (item.id case final id?) {
          return await _changeOne(
            tx,
            '''
UPDATE menu_items SET category_id = @categoryId:text, name = @name:jsonb,
  description = @description:jsonb, price_minor_units = @price:int8,
  currency_code = @currency:text, allergens = @allergens:_text,
  position = CASE WHEN category_id = @categoryId:text THEN position ELSE $end END
WHERE id = @id''',
            {...values, 'id': id},
          );
        }
        return await _changeOne(
          tx,
          '''
INSERT INTO menu_items (id, category_id, position, name, description,
  price_minor_units, currency_code, allergens)
VALUES (gen_random_uuid()::text, @categoryId:text, $end, @name:jsonb,
  @description:jsonb, @price:int8, @currency:text, @allergens:_text)''',
          values,
        );
      });

  /// Moves an item by one place within its category.
  Future<ApiResult<void>> moveItem(String id, {required bool isUp}) => _edit(
    (tx) => _move(
      tx,
      table: 'menu_items',
      among:
          'WHERE category_id = (SELECT category_id FROM menu_items '
          'WHERE id = @id)',
      id: id,
      isUp: isUp,
    ),
  );

  /// Deletes an item.
  Future<ApiResult<void>> deleteItem(String id) => _edit(
    (tx) => _changeOne(tx, 'DELETE FROM menu_items WHERE id = @id', {'id': id}),
  );

  /// Adds or changes a category.
  Future<ApiResult<void>> saveCategory(SaveMenuCategoryRequest category) =>
      _edit((tx) {
        final values = {
          'name': category.name.toJson(),
          'station': category.station?.name,
        };
        return switch (category.id) {
          final id? => _changeOne(
            tx,
            '''
UPDATE menu_categories SET name = @name:jsonb,
  station = coalesce(@station:text, station)
WHERE id = @id''',
            {...values, 'id': id},
          ),
          null => _changeOne(tx, '''
INSERT INTO menu_categories (id, position, name, station)
SELECT gen_random_uuid()::text, coalesce(max(position) + 1, 0), @name:jsonb,
  coalesce(@station:text, 'bar')
FROM menu_categories''', values),
        };
      });

  /// Moves a category by one place.
  Future<ApiResult<void>> moveCategory(String id, {required bool isUp}) =>
      _edit(
        (tx) =>
            _move(tx, table: 'menu_categories', among: '', id: id, isUp: isUp),
      );

  /// Deletes a category, unless there are items in it.
  Future<ApiResult<void>> deleteCategory(String id) => _edit((tx) async {
    final items = await tx.execute(
      Sql.named('SELECT 1 FROM menu_items WHERE category_id = @id LIMIT 1'),
      parameters: {'id': id},
    );
    return items.isEmpty
        ? await _changeOne(tx, 'DELETE FROM menu_categories WHERE id = @id', {
            'id': id,
          })
        : Err(_notEmpty);
  });

  /// Runs [change] while nobody else edits or imports the menu. Guests can
  /// still read it. After an error, nothing has changed.
  Future<ApiResult<void>> _edit(
    Future<ApiResult<void>> Function(TxSession tx) change,
  ) => _database.runTx((tx) async {
    await tx.execute('LOCK TABLE menu_categories IN SHARE ROW EXCLUSIVE MODE');
    final result = await change(tx);
    if (!result.isOk) {
      await tx.rollback();
    }
    return result;
  });

  static Future<ApiResult<void>> _changeOne(
    TxSession tx,
    String sql,
    Map<String, Object?> parameters,
  ) async {
    final result = await tx.execute(Sql.named(sql), parameters: parameters);
    return result.affectedRows == 0 ? Err(_notFound) : const Ok(null);
  }

  /// Moves [id] by one place in [table], within the rows that [among] picks.
  static Future<ApiResult<void>> _move(
    TxSession tx, {
    required String table,
    required String among,
    required String id,
    required bool isUp,
  }) async {
    final rows = await tx.execute(
      Sql.named('SELECT id FROM $table $among ORDER BY position, id'),
      parameters: {if (among.isNotEmpty) 'id': id},
    );
    final ids = [for (final row in rows) row.first! as String];
    final from = ids.indexOf(id);
    if (from < 0) {
      return Err(_notFound);
    }
    final to = isUp ? from - 1 : from + 1;
    if (to < 0 || to >= ids.length) {
      return const Ok(null); // It is there already.
    }
    ids
      ..removeAt(from)
      ..insert(to, id);
    await tx.execute(
      Sql.named('''
UPDATE $table SET position = sorted.position
FROM unnest(@ids:_text) WITH ORDINALITY AS sorted (id, position)
WHERE $table.id = sorted.id'''),
      parameters: {'ids': ids},
    );
    return const Ok(null);
  }
}

final _notFound = ApiError(
  code: .notFound,
  message: 'This is no longer on the menu.',
);
final _notEmpty = ApiError(
  code: .conflict,
  message: 'There are still items in this category.',
);
final _otherCurrency = ApiError(
  code: .validationFailed,
  message: 'Every price on the menu has to be in the same currency.',
  fieldErrors: const {'price': 'currency'},
);
