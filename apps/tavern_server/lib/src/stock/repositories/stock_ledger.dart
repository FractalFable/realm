import 'package:postgres/postgres.dart';
import 'package:tavern_core/tavern_core.dart';

/// How the levels in stock change. Everything here runs inside a transaction
/// that has locked its bills and orders already.
///
/// Locks go in one order, so that no two transactions wait for each other: the
/// rows of `stock_items` by id, then the menu.

/// Why a level changes: the values of `kind` in `stock_changes`.
enum StockChange {
  /// Guests ordered it.
  sold,

  /// An order was cancelled before anybody made it.
  returned,

  /// Staff said how much there is.
  counted,

  /// A delivery came.
  received,

  /// Staff opened the next container.
  opened,
}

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

/// Takes what a new order needs out of stock.
Future<void> takeStock(TxSession tx, String orderId) async {
  const uses = '''
FROM order_lines l JOIN stock_uses u ON u.item_id = l.item_id
WHERE l.order_id = @order:uuid''';
  final ids = await tx.execute(
    Sql.named('SELECT DISTINCT u.stock_id::text $uses'),
    parameters: {'order': orderId},
  );
  final locked = await lockStock(tx, [
    for (final row in ids) row.first! as String,
  ]);
  if (locked.isEmpty) {
    return;
  }
  // Again, because an admin may have changed the uses before the lock.
  final rows = await tx.execute(
    Sql.named('''
SELECT u.stock_id::text, sum(l.quantity * u.amount)::int8 $uses
GROUP BY u.stock_id'''),
    parameters: {'order': orderId},
  );
  final amounts = {for (final row in rows) row[0]! as String: row[1]! as int};
  await changeLevels(
    tx,
    {
      for (final stock in locked)
        if (amounts[stock.id] case final amount?)
          stock: stock.containerMl == null
              ? StockLevel(inStock: stock.level.inStock - amount)
              : StockLevel(
                  inStock: stock.level.inStock,
                  openMl: stock.level.openMl - amount,
                ),
    },
    .sold,
    orderId: orderId,
  );
}

/// Puts back what a cancelled order had taken, unless somebody has made a part
/// of it already.
///
/// What staff have counted since then stays as they said, and so does a
/// container that they have opened since then.
Future<void> returnStock(
  TxSession tx,
  String orderId, {
  required String accountId,
}) async {
  final sold = await tx.execute(
    Sql.named('''
SELECT stock_id::text, in_stock, open_ml, id FROM stock_changes
WHERE order_id = @order:uuid AND kind = 'sold'
  AND NOT EXISTS (SELECT 1 FROM order_finished_parts
    WHERE order_id = @order:uuid)
  AND NOT EXISTS (SELECT 1 FROM order_status_changes
    WHERE order_id = @order:uuid AND status = 'ready')'''),
    parameters: {'order': orderId},
  );
  final locked = await lockStock(tx, [
    for (final row in sold) row.first! as String,
  ]);
  if (locked.isEmpty) {
    return;
  }
  final counted = await tx.execute(
    Sql.named('''
SELECT DISTINCT c.stock_id::text FROM stock_changes c
JOIN stock_changes s ON s.stock_id = c.stock_id AND s.id < c.id
WHERE s.order_id = @order:uuid AND s.kind = 'sold'
  AND c.kind IN ('counted', 'opened')'''),
    parameters: {'order': orderId},
  );
  final skipped = {for (final row in counted) row.first! as String};
  final taken = {
    for (final row in sold)
      row[0]! as String: (inStock: row[1]! as int, openMl: row[2]! as int),
  };
  await changeLevels(
    tx,
    {
      for (final stock in locked)
        if (!skipped.contains(stock.id))
          stock: StockLevel(
            inStock: stock.level.inStock - taken[stock.id]!.inStock,
            openMl: stock.level.openMl - taken[stock.id]!.openMl,
          ),
    },
    .returned,
    orderId: orderId,
    accountId: accountId,
  );
}

/// Stores the new levels of locked rows, and why they changed.
///
/// The moment something runs out, its items on the menu become sold out. Once
/// there is some again, those items are available again. Only that moment
/// counts: something new, or something that an item starts to use, may be at 0
/// because nobody has counted it yet, so it does not hold an item back.
Future<void> changeLevels(
  TxSession tx,
  Map<LockedStock, StockLevel> levels,
  StockChange kind, {
  String? orderId,
  String? accountId,
}) async {
  for (final MapEntry(key: stock, value: level) in levels.entries) {
    await tx.execute(
      Sql.named('''
UPDATE stock_items SET in_stock = @pieces:int4, open_ml = @ml:int4
WHERE id = @id:uuid'''),
      parameters: {'id': stock.id, 'pieces': level.inStock, 'ml': level.openMl},
    );
    await tx.execute(
      Sql.named('''
INSERT INTO stock_changes
  (stock_id, kind, in_stock, open_ml, order_id, account_id)
VALUES (@id:uuid, @kind:text, @pieces:int4, @ml:int4, @order:uuid,
  @account:uuid)'''),
      parameters: {
        'id': stock.id,
        'kind': kind.name,
        'pieces': level.inStock - stock.level.inStock,
        'ml': level.openMl - stock.level.openMl,
        'order': orderId,
        'account': accountId,
      },
    );
  }
  List<String> changedTo({required bool isOut}) => [
    for (final MapEntry(key: stock, value: level) in levels.entries)
      if (stock.level.isOut != isOut && level.isOut == isOut) stock.id,
  ];
  await _sellOut(tx, changedTo(isOut: true));
  await makeAvailable(tx, changedTo(isOut: false));
}

/// Marks the items that need any of [stockIds] as sold out.
Future<void> _sellOut(TxSession tx, List<String> stockIds) async {
  if (stockIds.isEmpty) {
    return;
  }
  await lockMenu(tx);
  // Not those that staff have marked themselves: they stay sold out later.
  await tx.execute(
    Sql.named('''
UPDATE stock_uses u SET made_sold_out = true FROM menu_items i
WHERE u.stock_id = ANY(@ids:_uuid) AND i.id = u.item_id
  AND (i.is_available OR EXISTS (SELECT 1 FROM stock_uses o
    WHERE o.item_id = u.item_id AND o.made_sold_out))'''),
    parameters: {'ids': stockIds},
  );
  await tx.execute(
    Sql.named('''
UPDATE menu_items SET is_available = false
WHERE id IN (SELECT item_id FROM stock_uses
  WHERE stock_id = ANY(@ids:_uuid) AND made_sold_out)'''),
    parameters: {'ids': stockIds},
  );
}

/// Makes the items available that are sold out only because of [stockIds],
/// except for the items in [keep].
Future<void> makeAvailable(
  TxSession tx,
  List<String> stockIds, {
  List<String> keep = const [],
}) async {
  if (stockIds.isEmpty) {
    return;
  }
  await lockMenu(tx);
  final rows = await tx.execute(
    Sql.named('''
UPDATE stock_uses SET made_sold_out = false
WHERE stock_id = ANY(@ids:_uuid) AND made_sold_out
  AND item_id <> ALL(@keep:_text)
RETURNING item_id::text'''),
    parameters: {'ids': stockIds, 'keep': keep},
  );
  if (rows.isEmpty) {
    return;
  }
  await tx.execute(
    Sql.named('''
UPDATE menu_items i SET is_available = true
WHERE id = ANY(@items:_text) AND NOT EXISTS (SELECT 1 FROM stock_uses u
  WHERE u.item_id = i.id AND u.made_sold_out)'''),
    parameters: {
      'items': [for (final row in rows) row.first! as String],
    },
  );
}

/// Keeps everybody else from changing the menu until [tx] ends. Guests can
/// still read it. Lock the stock first.
Future<void> lockMenu(TxSession tx) =>
    tx.execute('LOCK TABLE menu_categories IN SHARE ROW EXCLUSIVE MODE');
