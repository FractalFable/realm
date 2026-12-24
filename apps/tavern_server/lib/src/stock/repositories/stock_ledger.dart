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
