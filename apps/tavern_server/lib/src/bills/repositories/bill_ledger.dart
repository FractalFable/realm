import 'package:postgres/postgres.dart';

/// What a bill comes to, in minor units of its currency. Refunds do not lower
/// what is paid, because the bill stays paid.
typedef BillBalance = ({int total, int paid, bool isWaiting});

/// Which rows `p` of `payment_events` still count: neither payments that somebody
/// has undone, nor the rows that undo them. Refunds count too.
const isNotUndone = '''
p.kind <> 'undo' AND NOT EXISTS (
  SELECT FROM payment_events u WHERE u.payment_id = p.id AND u.kind = 'undo'
)''';

/// Makes everything that pays, cancels, or moves wait for its turn until [tx]
/// ends. One venue has little of that, and this way the steps below need no
/// care about which bill to lock first.
///
/// Guests order without it. They lock their table and then its open bill, so
/// whoever has this lock takes those in the same order.
Future<void> lockAllBills(TxSession tx) =>
    tx.execute('SELECT pg_advisory_xact_lock(7236001)');

/// Locks a bill, so that no order arrives on it until [tx] ends. Gives its
/// currency and whether it is open, or `null` if there is no such bill.
Future<({String currency, bool isOpen})?> lockBill(
  TxSession tx,
  String billId,
) async {
  final rows = await tx.execute(
    Sql.named('''
SELECT currency_code, closed_at IS NULL FROM bills
WHERE id = @bill:uuid FOR NO KEY UPDATE'''),
    parameters: {'bill': billId},
  );
  return rows.isEmpty
      ? null
      : (currency: rows.single[0]! as String, isOpen: rows.single[1]! as bool);
}

/// The id of the table's open bill, which is new if there was none, or `null`
/// if that has another [currency]. The table has to be locked.
Future<String?> openBillOf(
  TxSession tx,
  String tableId, {
  required String currency,
}) async {
  // The lock keeps the bill open until the order is on it.
  final open = await tx.execute(
    Sql.named('''
SELECT id::text, currency_code FROM bills
WHERE table_id = @table:uuid AND closed_at IS NULL FOR NO KEY UPDATE'''),
    parameters: {'table': tableId},
  );
  if (open.isNotEmpty) {
    return open.single[1] == currency ? open.single.first! as String : null;
  }
  final added = await tx.execute(
    Sql.named('''
INSERT INTO bills (table_id, currency_code)
VALUES (@table:uuid, @currency:text) RETURNING id::text'''),
    parameters: {'table': tableId, 'currency': currency},
  );
  return added.single.first! as String;
}

/// The id of a new bill for one takeaway order.
Future<String> openTakeawayBill(
  TxSession tx, {
  required String currency,
}) async {
  final added = await tx.execute(
    Sql.named('''
INSERT INTO bills (is_takeaway, currency_code)
VALUES (true, @currency:text) RETURNING id::text'''),
    parameters: {'currency': currency},
  );
  return added.single.single! as String;
}

/// Adds up a locked bill. Cancelled orders cost nothing.
Future<BillBalance> balanceOf(TxSession tx, String billId) async {
  final rows = await tx.execute(
    Sql.named('''
SELECT
  (SELECT coalesce(sum(l.quantity * l.unit_price_minor_units), 0)::int8
   FROM orders o JOIN order_lines l ON l.order_id = o.id
   WHERE o.bill_id = @bill:uuid AND o.status <> 'cancelled'),
  (SELECT coalesce(sum(amount_minor_units), 0)::int8
   FROM payment_events WHERE bill_id = @bill:uuid AND kind <> 'refund'),
  EXISTS (SELECT 1 FROM orders WHERE bill_id = @bill:uuid
   AND status NOT IN ('served', 'cancelled'))'''),
    parameters: {'bill': billId},
  );
  final [total as int, paid as int, isWaiting as bool] = rows.single;
  return (total: total, paid: paid, isWaiting: isWaiting);
}

/// How much guests got back for a bill, in minor units of its currency.
Future<int> refundedOf(TxSession tx, String billId) async {
  final rows = await tx.execute(
    Sql.named('''
SELECT coalesce(-sum(amount_minor_units), 0)::int8
FROM payment_events WHERE bill_id = @bill:uuid AND kind = 'refund' '''),
    parameters: {'bill': billId},
  );
  return rows.single.single! as int;
}

/// Whether a bill ever had a payment, also if somebody has undone it. Such a
/// bill has to stay, because a payment never changes its bill.
Future<bool> hasPayments(TxSession tx, String billId) async {
  final rows = await tx.execute(
    Sql.named(
      'SELECT EXISTS (SELECT FROM payment_events WHERE bill_id = @bill:uuid)',
    ),
    parameters: {'bill': billId},
  );
  return rows.single.single! as bool;
}

/// What an order costs, in minor units of its bill's currency.
Future<int> priceOf(TxSession tx, String orderId) async {
  final rows = await tx.execute(
    Sql.named('''
SELECT coalesce(sum(quantity * unit_price_minor_units), 0)::int8
FROM order_lines WHERE order_id = @order:uuid'''),
    parameters: {'order': orderId},
  );
  return rows.single.first! as int;
}

/// Closes a locked bill if nothing is due. One that costs nothing at all stays
/// open until its orders are served.
///
/// If the venue's till makes the receipts, this also queues one. The payment
/// service makes none, so that goes for money from online too. The till may have
/// a bill already that was open in a restored backup, so staff have to look there
/// before that one is sent.
Future<void> closeIfSettled(TxSession tx, String billId) async {
  final (:total, :paid, :isWaiting) = await balanceOf(tx, billId);
  // More is paid than due only if an older server cancelled a paid order.
  if (total > paid || (paid == 0 && isWaiting)) {
    return;
  }
  await tx.execute(
    // The clock may have been set back since the bill was opened.
    Sql.named('''
WITH closed AS (
  UPDATE bills SET closed_at = greatest(now(), opened_at)
  WHERE id = @bill:uuid AND closed_at IS NULL
  RETURNING id, EXISTS (
    SELECT FROM last_restore WHERE restored_at >= opened_at
      -- Staff may have moved an old order to a new bill.
      OR restored_at >= (SELECT min(placed_at) FROM orders WHERE bill_id = bills.id)
  ) AS is_restored
)
INSERT INTO fiscal_receipts (bill_id, status, problem)
SELECT id, CASE WHEN is_restored THEN 'stopped' ELSE 'queued' END,
  CASE WHEN is_restored THEN 'unclear' END
FROM closed, fiscal_settings WHERE is_on AND @isPaid'''),
    parameters: {'bill': billId, 'isPaid': paid > 0},
  );
}
