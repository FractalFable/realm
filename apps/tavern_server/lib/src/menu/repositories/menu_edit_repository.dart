import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../activity/staff_changes.dart';
import '../../stock/repositories/stock_ledger.dart';
import 'category_hours.dart';
import 'menu_changes.dart';
import 'option_groups.dart';
import 'postgres_menu_repository.dart';

/// Makes single changes to the menu in Postgres.
///
/// If two people change the same thing, the last one wins. The activity log says
/// who did what: the account that is called `by` here. Moving something is not in
/// it.
final class MenuEditRepository(final Pool<void> _database) {
  /// Marks an item as sold out or available.
  Future<ApiResult<void>> setAvailability(
    String id, {
    required bool value,
    required String by,
  }) => _edit((tx) async {
    final result = await _setAvailable(
      tx,
      'menu_items',
      id,
      value: value,
      by: by,
    );
    // From now on it is as this person says, and not as the stock says.
    await forgetSoldOut(tx, .item, id);
    return result;
  });

  /// Adds or changes an item.
  Future<ApiResult<void>> saveItem(
    SaveMenuItemRequest item, {
    required String by,
  }) => _editOne(.item, item.id, by: by, (tx) async {
    final category = await tx.execute(
      Sql.named('SELECT 1 FROM menu_categories WHERE id = @id'),
      parameters: {'id': item.categoryId},
    );
    if (category.isEmpty) {
      return Err(_notFound);
    }
    final currency = item.price.currencyCode;
    if (await _useCurrency(tx, currency) case final error?) {
      return Err(error);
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
    // A new item has no groups yet, and an old app does not know about them.
    final saved = await tx.execute(
      Sql.named(
        item.id == null
            ? '''
INSERT INTO menu_items (id, category_id, position, name, description,
  price_minor_units, currency_code, allergens)
VALUES (gen_random_uuid()::text, @categoryId:text, $end, @name:jsonb,
  @description:jsonb, @price:int8, @currency:text, @allergens:_text)
RETURNING id::text'''
            : '''
UPDATE menu_items SET category_id = @categoryId:text, name = @name:jsonb,
  description = @description:jsonb, price_minor_units = @price:int8,
  currency_code = @currency:text, allergens = @allergens:_text,
  position = CASE WHEN category_id = @categoryId:text THEN position ELSE $end END
WHERE id = @id RETURNING id::text''',
      ),
      parameters: {...values, 'id': ?item.id},
    );
    if (saved.isEmpty) {
      return Err(_notFound);
    }
    final id = saved.single.single! as String;
    if (item.optionGroupIds case final groupIds?) {
      await tx.execute(
        Sql.named('DELETE FROM menu_item_option_groups WHERE item_id = @id'),
        parameters: {'id': id},
      );
      await insertItemGroups(tx, id, groupIds);
    }
    return Ok(id);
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
  Future<ApiResult<void>> deleteItem(String id, {required String by}) =>
      _editOne(
        .item,
        id,
        by: by,
        (tx) => _changeOne(
          tx,
          'DELETE FROM menu_items WHERE id = @id RETURNING id::text',
          {'id': id},
        ),
      );

  /// Adds or changes a category.
  Future<ApiResult<void>> saveCategory(
    SaveMenuCategoryRequest category, {
    required String by,
  }) => _editOne(.category, category.id, by: by, (tx) async {
    final values = {
      'name': category.name.toJson(),
      'station': category.station?.name,
    };
    final saved = switch (category.id) {
      final id? => await _changeOne(
        tx,
        '''
UPDATE menu_categories SET name = @name:jsonb,
  station = coalesce(@station:text, station)
WHERE id = @id RETURNING id::text''',
        {...values, 'id': id},
      ),
      null => await _changeOne(tx, '''
INSERT INTO menu_categories (id, position, name, station)
SELECT gen_random_uuid()::text, coalesce(max(position) + 1, 0), @name:jsonb,
  coalesce(@station:text, 'bar')
FROM menu_categories RETURNING id::text''', values),
    };
    if ((saved.valueOrNull, category.hours) case (final id?, final hours?)) {
      await saveCategoryHours(tx, id, hours);
    }
    return saved;
  });

  /// Moves a category by one place.
  Future<ApiResult<void>> moveCategory(String id, {required bool isUp}) =>
      _edit(
        (tx) =>
            _move(tx, table: 'menu_categories', among: '', id: id, isUp: isUp),
      );

  /// Deletes a category, unless there are items in it.
  Future<ApiResult<void>> deleteCategory(String id, {required String by}) =>
      _editOne(.category, id, by: by, (tx) async {
        final items = await tx.execute(
          Sql.named('SELECT 1 FROM menu_items WHERE category_id = @id LIMIT 1'),
          parameters: {'id': id},
        );
        return items.isEmpty
            ? await _changeOne(
                tx,
                'DELETE FROM menu_categories WHERE id = @id RETURNING id::text',
                {'id': id},
              )
            : Err(_notEmpty);
      });

  /// Marks an option as sold out or available.
  Future<ApiResult<void>> setOptionAvailability(
    String id, {
    required bool value,
    required String by,
  }) => _edit((tx) async {
    final result = await _setAvailable(
      tx,
      'menu_options',
      id,
      value: value,
      by: by,
    );
    await forgetSoldOut(tx, .option, id); // As for an item.
    return result;
  });

  /// Adds a group of options, or changes one. What was sold out stays so.
  Future<ApiResult<void>> saveOptionGroup(
    SaveOptionGroupRequest group, {
    required String by,
  }) => _editOne(.optionGroup, group.id, by: by, (tx) async {
    final saved = await tx.execute(
      Sql.named(
        group.id == null
            ? '''
INSERT INTO menu_option_groups (id, position, name, min_choices, max_choices)
SELECT gen_random_uuid()::text, coalesce(max(position) + 1, 0), @name:jsonb,
  @min:int4, @max:int4
FROM menu_option_groups RETURNING id::text'''
            : '''
UPDATE menu_option_groups SET name = @name:jsonb, min_choices = @min:int4,
  max_choices = @max:int4
WHERE id = @id RETURNING id::text''',
      ),
      parameters: {
        'id': ?group.id,
        'name': group.name.toJson(),
        'min': group.min,
        'max': group.max,
      },
    );
    if (saved.isEmpty) {
      return Err(_notFound);
    }
    final id = saved.single.single! as String;
    final old = await tx.execute(
      Sql.named(
        'DELETE FROM menu_options WHERE group_id = @id '
        'RETURNING id::text, is_available',
      ),
      parameters: {'id': id},
    );
    final wasAvailable = {
      for (final row in old) row[0]! as String: row[1]! as bool,
    };
    final currency = group.options.first.price.currencyCode;
    if (await _useCurrency(tx, currency) case final error?) {
      return Err(error);
    }
    final newIds = await tx.execute(
      Sql.named(
        'SELECT gen_random_uuid()::text FROM generate_series(1, @count:int4)',
      ),
      parameters: {'count': group.options.length},
    );
    await insertOptions(tx, id, [
      for (final (index, option) in group.options.indexed)
        MenuOptionDto(
          // One that somebody has deleted meanwhile comes back as new.
          id: wasAvailable.containsKey(option.id)
              ? option.id!
              : newIds[index].single! as String,
          name: option.name,
          price: option.price,
          allergens: option.allergens,
          isAvailable: wasAvailable[option.id] ?? true,
        ),
    ]);
    return Ok(id);
  });

  /// Deletes a group of options.
  Future<ApiResult<void>> deleteOptionGroup(String id, {required String by}) =>
      _editOne(
        .optionGroup,
        id,
        by: by,
        (tx) => _changeOne(
          tx,
          'DELETE FROM menu_option_groups WHERE id = @id RETURNING id::text',
          {'id': id},
        ),
      );

  /// Lets [plan] make a new menu out of the one that there is, while nobody else
  /// changes it. With `null` it stays as it is. Returns what [plan] says, which
  /// also says what the activity log has to know, if anything.
  ///
  /// Items and categories with the same id as before stay what they are to the
  /// stock and the recipes. This does not change the groups of options, which
  /// items have them, or what is sold out.
  Future<T> replaceWith<T>(
    (MenuDto?, ActivityChangeDto?, T) Function(MenuDto old) plan, {
    required String by,
  }) => _database.runTx((tx) async {
    await _lock(tx);
    final (menu, change, answer) = plan(
      await PostgresMenuRepository.readMenu(tx),
    );
    if (menu != null) {
      await _save(tx, menu);
      if (change != null) {
        await noteChange(tx, .menuImported, change, by: by);
      }
    }
    return answer;
  });

  static Future<void> _save(TxSession tx, MenuDto menu) async {
    final currency = menu.currencyCode;
    if (currency != null && await _useCurrency(tx, currency) != null) {
      throw StateError('The menu has another currency.');
    }
    await tx.execute(
      Sql.named('''
INSERT INTO menu_categories (id, position, name, station)
SELECT * FROM jsonb_to_recordset(@categories:jsonb)
  AS c (id text, position integer, name jsonb, station text)
ON CONFLICT (id) DO UPDATE SET position = excluded.position,
  name = excluded.name, station = excluded.station'''),
      parameters: {
        'categories': [
          for (final (position, category) in menu.categories.indexed)
            {
              'id': category.id,
              'position': position,
              'name': category.name.toJson(),
              'station': category.station.name,
            },
        ],
      },
    );
    await tx.execute(
      Sql.named('''
INSERT INTO menu_items (id, category_id, position, name, description,
  price_minor_units, currency_code, allergens)
SELECT * FROM jsonb_to_recordset(@items:jsonb)
  AS i (id text, category text, position integer, name jsonb,
    description jsonb, price bigint, currency text, allergens text[])
ON CONFLICT (id) DO UPDATE SET category_id = excluded.category_id,
  position = excluded.position, name = excluded.name,
  description = excluded.description,
  price_minor_units = excluded.price_minor_units,
  allergens = excluded.allergens'''),
      parameters: {
        'items': [
          for (final category in menu.categories)
            for (final (position, item) in category.items.indexed)
              {
                'id': item.id,
                'category': category.id,
                'position': position,
                'name': item.name.toJson(),
                'description': ?item.description?.toJson(),
                'price': item.price.minorUnits,
                'currency': item.price.currencyCode,
                'allergens': [for (final a in item.allergens) a.name],
              },
        ],
      },
    );
    await tx.execute(
      Sql.named('DELETE FROM menu_items WHERE id <> ALL(@ids:_text)'),
      parameters: {
        'ids': [
          for (final category in menu.categories)
            for (final item in category.items) item.id,
        ],
      },
    );
    await tx.execute(
      Sql.named('DELETE FROM menu_categories WHERE id <> ALL(@ids:_text)'),
      parameters: {
        'ids': [for (final category in menu.categories) category.id],
      },
    );
  }

  /// Keeps everyone else from changing the menu. Guests can still read it.
  static Future<void> _lock(TxSession tx) =>
      tx.execute('LOCK TABLE menu_categories IN SHARE ROW EXCLUSIVE MODE');

  /// Makes [code] the currency of the menu, or says why it cannot be.
  static Future<ApiError?> _useCurrency(TxSession tx, String code) async {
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
      parameters: {'code': code},
    );
    final rows = await tx.execute('SELECT code FROM menu_currency');
    return rows.single.single == code ? null : _otherCurrency;
  }

  /// Runs [change] while nobody else edits or imports the menu. Guests can
  /// still read it. After an error, nothing has changed.
  Future<ApiResult<void>> _edit(
    Future<ApiResult<void>> Function(TxSession tx) change,
  ) => _database.runTx((tx) async {
    await _lock(tx);
    final result = await change(tx);
    if (!result.isOk) {
      await tx.rollback();
    }
    return result;
  });

  /// Like [_edit], for a [change] of the [thing] with this [id], or of a new one.
  /// It returns the id, and the activity log gets what is different then.
  Future<ApiResult<void>> _editOne(
    MenuThing thing,
    String? id,
    Future<ApiResult<String>> Function(TxSession tx) change, {
    required String by,
  }) => _edit((tx) async {
    final before = await thing.look(tx, id);
    final result = await change(tx);
    if (result.valueOrNull case final id?) {
      final after = await thing.look(tx, id);
      await thing.note(tx, before: before, after: after, by: by);
    }
    return result.map((_) {});
  });

  /// Runs [sql], which returns the id of the only row that it changes.
  static Future<ApiResult<String>> _changeOne(
    TxSession tx,
    String sql,
    Map<String, Object?> parameters,
  ) async {
    final rows = await tx.execute(Sql.named(sql), parameters: parameters);
    return rows.isEmpty ? Err(_notFound) : Ok(rows.single.single! as String);
  }

  /// Marks a row of [table] as sold out or available.
  static Future<ApiResult<void>> _setAvailable(
    TxSession tx,
    String table,
    String id, {
    required bool value,
    required String by,
  }) async {
    final rows = await tx.execute(
      Sql.named('SELECT name::jsonb, is_available FROM $table WHERE id = @id'),
      parameters: {'id': id},
    );
    if (rows.isEmpty) {
      return Err(_notFound);
    }
    final [name, wasAvailable] = rows.single;
    if (wasAvailable != value) {
      await tx.execute(
        Sql.named('UPDATE $table SET is_available = @value WHERE id = @id'),
        parameters: {'id': id, 'value': value},
      );
      await noteChange(
        tx,
        value ? .availableAgain : .soldOut,
        ActivityChangeDto(
          item: LocalizedText.fromJson(name! as Map<String, Object?>),
        ),
        by: by,
      );
    }
    return const Ok(null);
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
