import 'package:postgres/postgres.dart';
import 'package:tavern_core/tavern_core.dart';

/// How the levels in stock change. Everything here runs inside a transaction
/// that has locked its bills and orders already.
///
/// Locks go in one order, so that no two transactions wait for each other: the
/// rows of `stock_items` by id, then the menu.

/// One row of `stock_items`, locked.
typedef LockedStock = ({String id, int? containerMl, StockLevel level});

/// Locks the things with these ids that still exist, and reads them.
Future<List<LockedStock>> lockStock(TxSession tx, List<String> ids) async {
  if (ids.isEmpty) {
    return const [];
  }
  final rows = await tx.execute(
    Sql.named('''
SELECT id::text, container_ml, in_stock, open_ml FROM stock_items
WHERE id = ANY(@ids:_uuid) ORDER BY id FOR UPDATE'''),
    parameters: {'ids': ids},
  );
  return [
    for (final row in rows)
      (
        id: row[0]! as String,
        containerMl: row[1] as int?,
        level: StockLevel(inStock: row[2]! as int, openMl: row[3]! as int),
      ),
  ];
}

/// Keeps everybody else from changing the menu until [tx] ends. Guests can
/// still read it. Lock the stock first.
Future<void> lockMenu(TxSession tx) =>
    tx.execute('LOCK TABLE menu_categories IN SHARE ROW EXCLUSIVE MODE');
