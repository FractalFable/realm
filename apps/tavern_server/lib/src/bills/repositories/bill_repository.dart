import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';
import '../../orders/repositories/order_repository.dart';
import '../../tables/repositories/table_repository.dart';
import 'bill_ledger.dart';

/// Reads open bills and records payments in Postgres.
class BillRepository(final Pool<void> _database) {
  /// Every open bill and every table, all as they were at one moment.
  Future<OpenBillsDto> open() => _database.runTx(
    settings: TransactionSettings(
      isolationLevel: .repeatableRead,
      accessMode: .readOnly,
    ),
    (tx) async {
      final tables = [
        for (final row in await tx.execute(
          '''
SELECT id::text, name::text, zone::text,
  plan_x, plan_y, plan_width, plan_height, plan_shape
FROM venue_tables
ORDER BY zone COLLATE natural_order NULLS FIRST, name COLLATE natural_order, id''',
        ))
          BillTableDto(
            id: row[0]! as String,
            table: GuestTableDto(
              name: row[1]! as String,
              zone: row[2] as String?,
            ),
            spot: TableRepository.spotFrom(row.sublist(3)),
          ),
      ];
      final openBills = await tx.execute('''
SELECT table_id::text, id::text, opened_at, currency_code FROM bills
WHERE closed_at IS NULL ORDER BY opened_at, id''');
      final bills = {
        for (final row in openBills)
          if (row.first case final String tableId) tableId: row,
      };
      final orders = <String, List<OrderDto>>{};
      for (final (:billId, :order) in await OrderRepository.read(
        tx,
        "status <> 'cancelled' "
        'AND bill_id IN (SELECT id FROM bills WHERE closed_at IS NULL)',
        const {},
      )) {
        (orders[billId] ??= []).add(order);
      }
      final payments = await _payments(tx, 'b.closed_at IS NULL', const {});
      final payingOnline = {
        for (final row in await tx.execute('''
SELECT bill_id::text FROM online_payments
WHERE status = 'pending' AND expires_at > now()'''))
          row.single! as String,
      };
      BillDto bill(ResultRow row, BillTableDto table) {
        final id = row[1]! as String;
        return _bill(
          id,
          table: table,
          openedAt: row[2]! as DateTime,
          currency: row[3]! as String,
          orders: orders[id] ?? const [],
          payments: payments[id] ?? const [],
          isPayingOnline: payingOnline.contains(id),
        );
      }

      return OpenBillsDto(
        tables: tables,
        moneyBack: await _moneyBack(tx),
        bills: [
          for (final table in tables)
            if (bills[table.id] case final row?) bill(row, table),
          for (final row in openBills)
            // Without an order that counts, there is nobody to collect it.
            if ((row[0], row[1], orders[row[1]]) case (
              null,
              final String id,
              [final order, ...],
            ))
              bill(row, BillTableDto(id: id, table: order.table)),
        ],
      );
    },
  );

  static BillDto _bill(
    String id, {
    required BillTableDto table,
    required DateTime openedAt,
    required String currency,
    required List<OrderDto> orders,
    required List<PaymentDto> payments,
    required bool isPayingOnline,
  }) {
    Money money(int minorUnits) =>
        Money(minorUnits: minorUnits, currencyCode: currency);
    final total = orders.fold(0, (sum, order) => sum + order.total.minorUnits);
    final paid = payments.fold(
      0,
      (sum, payment) => sum + payment.amount.minorUnits,
    );
    return BillDto(
      id: id,
      table: table,
      openedAt: openedAt,
      orders: orders,
      payments: payments,
      total: money(total),
      due: money(total - paid),
      isPayingOnline: isPayingOnline,
    );
  }

  /// The payments that count, by their bill, for the bills `b` with
  /// [condition].
  static Future<Map<String, List<PaymentDto>>> _payments(
    TxSession tx,
    String condition,
    Map<String, Object?> parameters,
  ) async {
    final payments = <String, List<PaymentDto>>{};
    for (final row in await tx.execute(
      Sql.named('''
SELECT p.bill_id::text, p.id, p.method, p.amount_minor_units, b.currency_code,
  p.method <> 'online'
    AND NOT EXISTS (
      SELECT FROM payment_events r WHERE r.bill_id = p.bill_id AND r.kind = 'refund'
    )
    AND NOT EXISTS (SELECT FROM cash_report_payments c WHERE c.payment_id = p.id),
  (SELECT -sum(amount_minor_units) FROM payment_events r
   WHERE r.payment_id = p.id)::int8
FROM payment_events p JOIN bills b ON b.id = p.bill_id
WHERE $condition AND p.kind = 'payment' AND $isNotUndone ORDER BY p.id'''),
      parameters: parameters,
    )) {
      (payments[row[0]! as String] ??= []).add(
        PaymentDto(
          id: row[1]! as int,
          method: .fromName(row[2]! as String),
          amount: Money(
            minorUnits: row[3]! as int,
            currencyCode: row[4]! as String,
          ),
          canUndo: row[5]! as bool,
          refunded: switch (row[6] as int?) {
            null => null,
            final back => Money(
              minorUnits: back,
              currencyCode: row[4]! as String,
            ),
          },
        ),
      );
    }
    return payments;
  }

  /// How many paid bills one answer has at most.
  static const paidPageSize = 30;

  /// The bills that guests have paid, the last one first: those that closed
  /// before the bill [after], or the newest.
  Future<PaidBillsDto> paid({required String? after}) async {
    if (after != null && !isUuid(after)) {
      return PaidBillsDto(bills: const [], hasMore: false);
    }
    return await _database.runTx(
      settings: TransactionSettings(
        isolationLevel: .repeatableRead,
        accessMode: .readOnly,
      ),
      (tx) async {
        final rows = await tx.execute(
          Sql.named('''
SELECT b.id::text, b.closed_at, o.table_name::text, o.table_zone::text,
  b.is_takeaway
FROM bills b CROSS JOIN LATERAL (
  SELECT table_name, table_zone FROM orders WHERE bill_id = b.id
  ORDER BY number DESC LIMIT 1
) o
WHERE b.closed_at IS NOT NULL
  AND (@after:uuid IS NULL OR (b.closed_at, b.id)
    < (SELECT closed_at, id FROM bills WHERE id = @after:uuid))
  AND EXISTS (
    SELECT FROM payment_events p WHERE p.bill_id = b.id AND $isNotUndone
  )
ORDER BY b.closed_at DESC, b.id DESC LIMIT ${paidPageSize + 1}'''),
          parameters: {'after': after},
        );
        final payments = await _payments(tx, 'b.id = ANY(@bills:_uuid)', {
          'bills': [for (final row in rows) row.first],
        });
        return PaidBillsDto(
          bills: [
            for (final [id, closedAt, name, zone, isTakeaway] in rows.take(
              paidPageSize,
            ))
              PaidBillDto(
                id: id! as String,
                table: GuestTableDto(
                  name: name! as String,
                  zone: zone as String?,
                  isTakeaway: isTakeaway! as bool,
                ),
                closedAt: closedAt! as DateTime,
                total: payments[id]!
                    .map((payment) => payment.amount)
                    .reduce((a, b) => a + b),
                payments: payments[id]!,
              ),
          ],
          hasMore: rows.length > paidPageSize,
        );
      },
    );
  }

  static Future<List<MoneyBackDto>> _moneyBack(TxSession tx) async => [
    for (final row in await tx.execute('''
SELECT p.id::text, p.table_name::text, p.table_zone::text,
  p.excess_minor_units, b.currency_code, p.paid_at, b.is_takeaway
FROM online_payments p JOIN bills b ON b.id = p.bill_id
WHERE p.excess_minor_units > 0 AND p.returned_at IS NULL
ORDER BY p.paid_at, p.id'''))
      MoneyBackDto(
        id: row[0]! as String,
        table: GuestTableDto(
          name: row[1]! as String,
          zone: row[2] as String?,
          isTakeaway: row[6]! as bool,
        ),
        amount: Money(
          minorUnits: row[3]! as int,
          currencyCode: row[4]! as String,
        ),
        paidAt: row[5]! as DateTime,
      ),
  ];

  /// Notes that [accountId] gave a guest back what they paid for nothing. Does
  /// nothing if somebody has already.
  Future<ApiResult<void>> finishMoneyBack(
    String id, {
    required String accountId,
  }) async {
    if (!isUuid(id)) {
      return Err(_noMoneyBack);
    }
    final rows = await _database.execute(
      Sql.named('''
UPDATE online_payments SET
  returned_by = CASE WHEN returned_at IS NULL THEN @account:uuid
    ELSE returned_by END,
  returned_at = coalesce(returned_at, now())
WHERE id = @id:uuid AND excess_minor_units > 0 RETURNING 1'''),
      parameters: {'id': id, 'account': accountId},
    );
    return rows.isEmpty ? Err(_noMoneyBack) : const Ok(null);
  }

  /// Records a payment that [accountId] took, unless it has been already, and
  /// closes the bill if nothing else is due.
  Future<ApiResult<void>> pay(
    RecordPaymentRequest request, {
    required String accountId,
  }) async {
    final RecordPaymentRequest(:key, :billId, :method, :amount) = request;
    if (!isUuid(billId)) {
      return Err(_noBill);
    }
    return await _database.runTx((tx) async {
      await lockAllBills(tx);
      final known = await tx.execute(
        Sql.named('''
SELECT p.bill_id::text, method, amount_minor_units, currency_code,
  $isNotUndone
FROM payment_events p JOIN bills ON bills.id = p.bill_id WHERE key = @key'''),
        parameters: {'key': key.value},
      );
      if (known.isNotEmpty) {
        final [bill, by, units, currency, counts as bool] = known.single;
        final isSame =
            (bill, by, units, currency) ==
            (billId, method.name, amount.minorUnits, amount.currencyCode);
        // After an undo, a success would promise money that counts nowhere.
        return isSame
            ? (counts ? const Ok(null) : Err(_undonePayment))
            : Err(_otherPayment);
      }
      final bill = await lockBill(tx, billId);
      if (bill == null) {
        return Err(_noBill);
      }
      final (:total, :paid, isWaiting: _) = await balanceOf(tx, billId);
      if (!bill.isOpen ||
          bill.currency != amount.currencyCode ||
          amount.minorUnits > total - paid) {
        return Err(_lessDue);
      }
      await tx.execute(
        Sql.named('''
INSERT INTO payment_events (key, bill_id, method, amount_minor_units, account_id)
VALUES (@key, @bill:uuid, @method, @amount:int8, @account:uuid)'''),
        parameters: {
          'key': key.value,
          'bill': billId,
          'method': method.name,
          'amount': amount.minorUnits,
          'account': accountId,
        },
      );
      await closeIfSettled(tx, billId);
      return const Ok(null);
    });
  }
}

final _noMoneyBack = ApiError(
  code: .notFound,
  message: 'No guest is owed this money.',
);
final _noBill = ApiError(
  code: .notFound,
  message: 'No such bill.',
  fieldErrors: const {'bill': 'unknown'},
);
final _lessDue = ApiError(
  code: .conflict,
  message: 'Less than this is due. The bill has changed.',
  fieldErrors: const {'amount': 'due'},
);
final _undonePayment = ApiError(
  code: .conflict,
  message: 'This payment was undone. Take the money as a new one.',
  fieldErrors: const {'key': 'undone'},
);
final _otherPayment = ApiError(
  code: .conflict,
  message: 'This key belongs to another payment.',
  fieldErrors: const {'key': 'taken'},
);
