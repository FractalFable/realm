import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';
import 'stock_ledger.dart';

/// Reads and changes what the venue counts in Postgres.
class StockRepository(final Pool<void> _database) {
  /// Everything that the venue counts, by name. Uses by what is no longer on
  /// the menu are left out.
  Future<StockListDto> load() => _database.runTx(
    // All of it as it was at one moment.
    settings: TransactionSettings(
      isolationLevel: .repeatableRead,
      accessMode: .readOnly,
    ),
    _load,
  );

  static Future<StockListDto> _load(TxSession tx) async {
    final optionUses = <String, List<StockOptionUseDto>>{};
    for (final row in await tx.execute('''
SELECT u.stock_id::text, o.id::text, u.amount
FROM stock_option_uses u JOIN menu_options o ON o.id = u.option_id
JOIN menu_option_groups g ON g.id = o.group_id
ORDER BY g.position, g.id, o.position, o.id''')) {
      (optionUses[row[0]! as String] ??= []).add(
        StockOptionUseDto(optionId: row[1]! as String, amount: row[2]! as int),
      );
    }
    final rows = await tx.execute(
      '''
SELECT s.id::text, s.name::text, container_ml, in_stock, open_ml, low_at,
  i.id::text, u.amount, supplier, fill_to
FROM stock_items s
LEFT JOIN (stock_uses u JOIN menu_items i ON i.id = u.item_id
    JOIN menu_categories c ON c.id = i.category_id)
  ON u.stock_id = s.id
ORDER BY s.name COLLATE "und-x-icu", s.id, c.position, c.id, i.position, i.id''',
    );
    final byId = <String, List<ResultRow>>{};
    for (final row in rows) {
      (byId[row.first! as String] ??= []).add(row);
    }
    return StockListDto([
      for (final MapEntry(key: id, value: rows) in byId.entries)
        StockItemDto(
          id: id,
          name: rows.first[1]! as String,
          containerMl: rows.first[2] as int?,
          level: StockLevel(
            inStock: rows.first[3]! as int,
            openMl: rows.first[4]! as int,
          ),
          lowAt: rows.first[5]! as int,
          uses: [
            for (final row in rows)
              if (row[6] case final String itemId)
                StockUseDto(itemId: itemId, amount: row[7]! as int),
          ],
          optionUses: optionUses[id] ?? const [],
          ordering: StockOrderingDto(
            supplier: rows.first[8] as String?,
            fillTo: rows.first[9] as int?,
          ),
        ),
    ]);
  }

  /// Adds something to count, or changes it, and replaces its uses.
  Future<ApiResult<void>> save(SaveStockItemRequest request) async {
    final id = request.id;
    if (id != null && !isUuid(id)) {
      return Err(_notFound);
    }
    // The uses to store, by the id on the menu.
    final users = <StockUser, Map<String, int>>{
      .item: {for (final use in request.uses) use.itemId: use.amount},
      .option: ?switch (request.optionUses) {
        final uses? => {for (final use in uses) use.optionId: use.amount},
        null => null, // They stay as they are.
      },
    };
    try {
      return await _database.runTx((tx) async {
        final values = {
          'name': request.name,
          'container': request.containerMl,
          'low': request.lowAt,
          'supplier': request.ordering?.supplier,
          'fill': request.ordering?.fillTo,
        };
        if (id != null) {
          final stock = (await lockStock(tx, [id])).firstOrNull;
          if (stock == null) {
            return Err(_notFound);
          }
          if ((stock.containerMl == null) != (request.containerMl == null)) {
            return Err(_otherKind);
          }
        }
        await lockMenu(tx);
        for (final MapEntry(key: user, value: amounts) in users.entries) {
          final found = await tx.execute(
            Sql.named('SELECT 1 FROM ${user.menu} WHERE id = ANY(@ids:_text)'),
            parameters: {
              'ids': [...amounts.keys],
            },
          );
          if (found.length != amounts.length) {
            return Err(_noItem);
          }
        }
        final String stockId;
        if (id == null) {
          final rows = await tx.execute(
            Sql.named('''
INSERT INTO stock_items (name, container_ml, low_at, supplier, fill_to)
VALUES (@name:text, @container:int4, @low:int4, @supplier:text, @fill:int4)
RETURNING id::text'''),
            parameters: values,
          );
          stockId = rows.single.first! as String;
        } else {
          stockId = id;
          await tx.execute(
            Sql.named('''
UPDATE stock_items SET name = @name:text, container_ml = @container:int4,
  low_at = @low:int4,
  supplier = CASE WHEN @orders:boolean THEN @supplier:text ELSE supplier END,
  fill_to = CASE WHEN @orders:boolean THEN @fill:int4 ELSE fill_to END
WHERE id = @id:uuid'''),
            parameters: {
              ...values,
              'id': id,
              'orders': request.ordering != null,
            },
          );
        }
        for (final MapEntry(key: user, value: amounts) in users.entries) {
          await _replaceUses(tx, stockId, user, amounts);
        }
        return const Ok(null);
      });
    } on UniqueViolationException catch (e) {
      if (e.constraintName != 'stock_items_name_key') {
        rethrow;
      }
      return Err(_taken);
    }
  }

  /// Stores how much each [user] with an id in [amounts] takes, and that no
  /// other one does.
  static Future<void> _replaceUses(
    TxSession tx,
    String stockId,
    StockUser user,
    Map<String, int> amounts,
  ) async {
    final StockUser(:uses, :id) = user;
    final ids = [...amounts.keys];
    await releaseUses(tx, user, [stockId], keep: ids);
    await tx.execute(
      Sql.named('''
DELETE FROM $uses WHERE stock_id = @stock:uuid AND $id <> ALL(@ids:_text)'''),
      parameters: {'stock': stockId, 'ids': ids},
    );
    await tx.execute(
      Sql.named('''
INSERT INTO $uses (stock_id, $id, amount)
SELECT @stock:uuid, id, amount
FROM unnest(@ids:_text, @amounts:_int4) AS wanted (id, amount)
ON CONFLICT (stock_id, $id) DO UPDATE SET amount = excluded.amount'''),
      parameters: {
        'stock': stockId,
        'ids': ids,
        'amounts': [...amounts.values],
      },
    );
  }

  /// Stops counting something, and forgets its history.
  Future<ApiResult<void>> delete(String id) => _change(id, (tx, _) async {
    await makeAvailable(tx, [id]);
    await tx.execute(
      Sql.named('DELETE FROM stock_items WHERE id = @id:uuid'),
      parameters: {'id': id},
    );
    return const Ok(null);
  });

  /// Stores how much [accountId] has counted.
  Future<ApiResult<void>> count(
    String id,
    StockLevel level, {
    required String accountId,
  }) => _change(id, (tx, stock) async {
    if (stock.containerMl == null && level.openMl != 0) {
      return Err(_otherKind);
    }
    await changeLevels(tx, {stock: level}, .counted, accountId: accountId);
    return const Ok(null);
  });

  /// Adds [count] pieces or full containers.
  Future<ApiResult<void>> receive(
    String id,
    int count, {
    required String accountId,
  }) => _change(id, (tx, stock) async {
    final level = stock.level;
    final inStock = level.inStock + count;
    if (!isStockCount(inStock) && inStock > 0) {
      return Err(_tooMany);
    }
    await changeLevels(
      tx,
      {stock: StockLevel(inStock: inStock, openMl: level.openMl)},
      .received,
      accountId: accountId,
    );
    return const Ok(null);
  });

  /// Opens the next container, if there are still [inStock] full ones.
  ///
  /// It works also if there should be none: then somebody forgot to count one.
  Future<ApiResult<void>> openNext(
    String id, {
    required int inStock,
    required String accountId,
  }) => _change(id, (tx, stock) async {
    final (id: _, :containerMl, :level) = stock;
    if (containerMl == null) {
      return Err(_otherKind);
    }
    if (level.inStock != inStock) {
      return Err(_wasFaster);
    }
    await changeLevels(
      tx,
      {
        stock: StockLevel(
          inStock: inStock > 0 ? inStock - 1 : 0,
          openMl: containerMl,
        ),
      },
      .opened,
      accountId: accountId,
    );
    return const Ok(null);
  });

  /// Runs [change] on the locked row with this [id].
  Future<ApiResult<void>> _change(
    String id,
    Future<ApiResult<void>> Function(TxSession tx, LockedStock stock) change,
  ) async => isUuid(id)
      ? await _database.runTx(
          (tx) async => switch (await lockStock(tx, [id])) {
            [final stock] => await change(tx, stock),
            _ => Err(_notFound),
          },
        )
      : Err(_notFound);
}

final _notFound = ApiError(code: .notFound, message: 'It is no longer there.');
final _noItem = ApiError(
  code: .notFound,
  message: 'Something here is no longer on the menu.',
  fieldErrors: const {'uses': 'notFound'},
);
final _otherKind = ApiError(
  code: .validationFailed,
  message: 'Pieces have no container, and containers need one.',
  fieldErrors: const {'containerMl': 'invalid'},
);
final _taken = ApiError(
  code: .conflict,
  message: 'There is already something with this name.',
  fieldErrors: const {'name': 'taken'},
);
final _tooMany = ApiError(
  code: .validationFailed,
  message: 'There can be up to $maxStockCount.',
  fieldErrors: const {'count': 'invalid'},
);
final _wasFaster = ApiError(
  code: .conflict,
  message: 'The number of full containers has changed.',
  fieldErrors: const {'inStock': 'changed'},
);
