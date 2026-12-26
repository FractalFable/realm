import 'dart:math';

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

  /// Staff took something off an order before anybody made it.
  removed,

  /// An order was cancelled before anybody made it.
  returned,

  /// Staff said how much there is.
  counted,

  /// A delivery came.
  received,

  /// Staff opened the next container.
  opened,
}

/// What on the menu takes from the stock, each with a table of its own.
enum StockUser(
  /// The table that says how much each takes.
  final String uses,

  /// The column of [uses] with the id on the menu.
  final String id,

  /// The table of the menu.
  final String menu,
) {
  /// An item.
  item('stock_uses', 'item_id', 'menu_items'),

  /// A choice or an extra. It takes on top of what its item takes.
  option('stock_option_uses', 'option_id', 'menu_options'),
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
FROM (
  SELECT u.stock_id, l.quantity::int8 * u.amount AS amount
  FROM order_lines l JOIN stock_uses u ON u.item_id = l.item_id
  WHERE l.order_id = @order:uuid
  UNION ALL
  SELECT u.stock_id, l.quantity::int8 * u.amount
  FROM order_lines l CROSS JOIN jsonb_array_elements(l.options) o
  JOIN stock_option_uses u ON u.option_id = o->>'id'
  WHERE l.order_id = @order:uuid
) taken''';
  final ids = await tx.execute(
    Sql.named('SELECT DISTINCT stock_id::text $uses'),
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
SELECT stock_id::text, sum(amount)::int8 $uses
GROUP BY stock_id'''),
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

/// Whether somebody has made any part of an order.
Future<bool> isPartlyMade(TxSession tx, String orderId) async {
  final made = await tx.execute(
    Sql.named('''
SELECT EXISTS (SELECT 1 FROM order_finished_parts WHERE order_id = @order:uuid)
  OR EXISTS (SELECT 1 FROM order_status_changes
    WHERE order_id = @order:uuid AND status IN ('ready', 'served'))'''),
    parameters: {'order': orderId},
  );
  return made.single.single! as bool;
}

/// Puts back what a cancelled order had taken, unless somebody has made a part
/// of it already.
Future<void> returnStock(
  TxSession tx,
  String orderId, {
  required String accountId,
}) async {
  if (await isPartlyMade(tx, orderId)) {
    return;
  }
  await _giveBack(
    tx,
    await _takenBy(tx, orderId),
    .returned,
    orderId: orderId,
    accountId: accountId,
  );
}

/// Puts back what [quantity] pieces of a line of an order had taken, unless its
/// station has made them already. Call this while the line is still whole, and
/// not together with [returnStock], or the stock is locked in the wrong order.
Future<void> returnStockOfLine(
  TxSession tx,
  String orderId, {
  required int position,
  required int quantity,
  required String accountId,
}) async {
  final rows = await tx.execute(
    Sql.named('''
WITH line AS (
  SELECT item_id, options FROM order_lines l
  WHERE order_id = @order:uuid AND position = @position:int4
    AND NOT EXISTS (SELECT 1 FROM order_finished_parts f
      WHERE f.order_id = l.order_id AND f.station = l.station)
    AND NOT EXISTS (SELECT 1 FROM order_status_changes
      WHERE order_id = @order:uuid AND status IN ('ready', 'served'))
)
SELECT stock_id::text, sum(amount)::int8 * @quantity::int4 FROM (
  SELECT u.stock_id, u.amount
  FROM line l JOIN stock_uses u ON u.item_id = l.item_id
  UNION ALL
  SELECT u.stock_id, u.amount
  FROM line l CROSS JOIN jsonb_array_elements(l.options) o
  JOIN stock_option_uses u ON u.option_id = o->>'id'
) used GROUP BY stock_id'''),
    parameters: {'order': orderId, 'position': position, 'quantity': quantity},
  );
  final uses = {for (final row in rows) row[0]! as String: row[1]! as int};
  final taken = await _takenBy(tx, orderId);
  // An admin may have changed since then how much one takes. The order never
  // gives back more than it has taken.
  await _giveBack(
    tx,
    {
      for (final MapEntry(key: id, value: amount) in uses.entries)
        if (taken[id] case (:final inStock, :final openMl))
          id: (inStock: min(inStock, amount), openMl: min(openMl, amount)),
    },
    .removed,
    orderId: orderId,
    accountId: accountId,
  );
}

/// One of the two numbers is always 0.
typedef _Amount = ({int inStock, int openMl});

/// What an order has taken and not given back, by the ids of the stock.
Future<Map<String, _Amount>> _takenBy(TxSession tx, String orderId) async {
  final rows = await tx.execute(
    Sql.named('''
SELECT stock_id::text, -sum(in_stock)::int8, -sum(open_ml)::int8
FROM stock_changes
WHERE order_id = @order:uuid AND kind IN ('sold', 'removed')
GROUP BY stock_id'''),
    parameters: {'order': orderId},
  );
  return {
    for (final row in rows)
      row[0]! as String: (inStock: row[1]! as int, openMl: row[2]! as int),
  };
}

/// Puts back what an order had taken.
///
/// What staff have counted since then stays as they said, and so does a
/// container that they have opened since then.
Future<void> _giveBack(
  TxSession tx,
  Map<String, _Amount> back,
  StockChange kind, {
  required String orderId,
  required String accountId,
}) async {
  final locked = await lockStock(tx, [
    for (final MapEntry(:key, :value) in back.entries)
      if (value != (inStock: 0, openMl: 0)) key,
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
  await changeLevels(
    tx,
    {
      for (final stock in locked)
        if (!skipped.contains(stock.id))
          stock: StockLevel(
            inStock: stock.level.inStock + back[stock.id]!.inStock,
            openMl: stock.level.openMl + back[stock.id]!.openMl,
          ),
    },
    kind,
    orderId: orderId,
    accountId: accountId,
  );
}

/// Stores the new levels of locked rows, and why they changed.
///
/// The moment something runs out, the items and options that need it become sold
/// out. Once there is some again, they are available again. Only that moment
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

/// Marks the items and options that need any of [stockIds] as sold out.
Future<void> _sellOut(TxSession tx, List<String> stockIds) async {
  if (stockIds.isEmpty) {
    return;
  }
  await lockMenu(tx);
  for (final StockUser(:uses, :id, :menu) in StockUser.values) {
    // Not those that staff have marked themselves: they stay sold out later.
    await tx.execute(
      Sql.named('''
UPDATE $uses u SET made_sold_out = true FROM $menu m
WHERE u.stock_id = ANY(@ids:_uuid) AND m.id = u.$id
  AND (m.is_available OR EXISTS (SELECT 1 FROM $uses o
    WHERE o.$id = u.$id AND o.made_sold_out))'''),
      parameters: {'ids': stockIds},
    );
    await tx.execute(
      Sql.named('''
UPDATE $menu SET is_available = false
WHERE id IN (SELECT $id FROM $uses
  WHERE stock_id = ANY(@ids:_uuid) AND made_sold_out)'''),
      parameters: {'ids': stockIds},
    );
  }
}

/// Makes everything available that is sold out only because of [stockIds].
Future<void> makeAvailable(TxSession tx, List<String> stockIds) async {
  if (stockIds.isEmpty) {
    return;
  }
  await lockMenu(tx);
  for (final user in StockUser.values) {
    await releaseUses(tx, user, stockIds);
  }
}

/// Makes each [user] available that is sold out only because of [stockIds],
/// except for those in [keep]. Lock the menu first.
Future<void> releaseUses(
  TxSession tx,
  StockUser user,
  List<String> stockIds, {
  List<String> keep = const [],
}) async {
  final StockUser(:uses, :id, :menu) = user;
  final rows = await tx.execute(
    Sql.named('''
UPDATE $uses SET made_sold_out = false
WHERE stock_id = ANY(@ids:_uuid) AND made_sold_out
  AND $id <> ALL(@keep:_text)
RETURNING $id::text'''),
    parameters: {'ids': stockIds, 'keep': keep},
  );
  if (rows.isEmpty) {
    return;
  }
  await tx.execute(
    Sql.named('''
UPDATE $menu m SET is_available = true
WHERE id = ANY(@released:_text) AND NOT EXISTS (SELECT 1 FROM $uses u
  WHERE u.$id = m.id AND u.made_sold_out)'''),
    parameters: {
      'released': [for (final row in rows) row.first! as String],
    },
  );
}

/// Forgets that the stock made [user] with this [id] on the menu sold out, or
/// everything if [id] is `null`. Lock the menu first.
Future<void> forgetSoldOut(TxSession tx, StockUser user, [String? id]) =>
    tx.execute(
      Sql.named('''
UPDATE ${user.uses} SET made_sold_out = false
WHERE made_sold_out AND (@id:text IS NULL OR ${user.id} = @id:text)'''),
      parameters: {'id': id},
    );

/// Keeps everybody else from changing the menu until [tx] ends. Guests can
/// still read it. Lock the stock first.
Future<void> lockMenu(TxSession tx) =>
    tx.execute('LOCK TABLE menu_categories IN SHARE ROW EXCLUSIVE MODE');
