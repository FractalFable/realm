import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';
import '../../orders/repositories/order_repository.dart';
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
SELECT id::text, name::text, zone::text FROM venue_tables
ORDER BY zone COLLATE natural_order NULLS FIRST, name COLLATE natural_order, id''',
        ))
          BillTableDto(
            id: row[0]! as String,
            table: GuestTableDto(
              name: row[1]! as String,
              zone: row[2] as String?,
            ),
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
      for (final row in await tx.execute('''
SELECT bill_id::text, method, amount_minor_units
FROM payment_events JOIN bills ON bills.id = bill_id
WHERE closed_at IS NULL ORDER BY payment_events.id''')) {
        (payments[row[0]! as String] ??= []).add((
          .fromName(row[1]! as String),
          row[2]! as int,
        ));
      }
      return OpenBillsDto(
        tables: tables,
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
    );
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
