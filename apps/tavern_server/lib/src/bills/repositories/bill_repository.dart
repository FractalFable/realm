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
      final bills = {
        for (final row in await tx.execute('''
SELECT table_id::text, id::text, opened_at, currency_code FROM bills
WHERE closed_at IS NULL'''))
          row.first! as String: row,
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
      final payments = <String, List<(PaymentMethod, int)>>{};
      for (final row in await tx.execute(
        '''
SELECT p.bill_id::text, p.method, p.amount_minor_units
FROM payment_events p JOIN bills b ON b.id = p.bill_id
WHERE b.closed_at IS NULL AND p.kind = 'payment' AND $isNotUndone ORDER BY p.id''',
      )) {
        (payments[row[0]! as String] ??= []).add((
          .fromName(row[1]! as String),
          row[2]! as int,
        ));
      }
      final payingOnline = {
        for (final row in await tx.execute('''
SELECT bill_id::text FROM online_payments
WHERE status = 'pending' AND expires_at > now()'''))
          row.single! as String,
      };
      return OpenBillsDto(
        tables: tables,
        moneyBack: await _moneyBack(tx),
        bills: [
          for (final table in tables)
            if (bills[table.id] case [
              _,
              final String id,
              final DateTime openedAt,
              final String currency,
            ])
              _bill(
                id,
                table: table,
                openedAt: openedAt,
                currency: currency,
                orders: orders[id] ?? const [],
                payments: payments[id] ?? const [],
                isPayingOnline: payingOnline.contains(id),
              ),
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
    required List<(PaymentMethod, int)> payments,
    required bool isPayingOnline,
  }) {
    Money money(int minorUnits) =>
        Money(minorUnits: minorUnits, currencyCode: currency);
    final total = orders.fold(0, (sum, order) => sum + order.total.minorUnits);
    final paid = payments.fold(0, (sum, payment) => sum + payment.$2);
    return BillDto(
      id: id,
      table: table,
      openedAt: openedAt,
      orders: orders,
      payments: [
        for (final (method, amount) in payments)
          PaymentDto(method: method, amount: money(amount)),
      ],
      total: money(total),
      due: money(total - paid),
      isPayingOnline: isPayingOnline,
    );
  }

  static Future<List<MoneyBackDto>> _moneyBack(TxSession tx) async => [
    for (final row in await tx.execute('''
SELECT p.id::text, p.table_name::text, p.table_zone::text,
  p.excess_minor_units, b.currency_code, p.paid_at
FROM online_payments p JOIN bills b ON b.id = p.bill_id
WHERE p.excess_minor_units > 0 AND p.returned_at IS NULL
ORDER BY p.paid_at, p.id'''))
      MoneyBackDto(
        id: row[0]! as String,
        table: GuestTableDto(name: row[1]! as String, zone: row[2] as String?),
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
SELECT bill_id::text, method, amount_minor_units, currency_code
FROM payment_events JOIN bills ON bills.id = bill_id WHERE key = @key'''),
        parameters: {'key': key.value},
      );
      if (known.isNotEmpty) {
        final [bill, by, units, currency] = known.single;
        final isSame =
            (bill, by, units, currency) ==
            (billId, method.name, amount.minorUnits, amount.currencyCode);
        return isSame ? const Ok(null) : Err(_otherPayment);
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
final _otherPayment = ApiError(
  code: .conflict,
  message: 'This key belongs to another payment.',
  fieldErrors: const {'key': 'taken'},
);
