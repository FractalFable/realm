import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../../db/uuid.dart';
import 'bill_ledger.dart';

/// Moves bills and orders between tables in Postgres.
class BillMoveRepository(final Pool<void> _database) {
  /// Moves a bill to another table. If that has an open bill, all orders end up
  /// on the one that has payments, because a payment never changes its bill.
  Future<ApiResult<void>> moveBill(String id, {required String tableId}) =>
      _move(id, tableId, billOf: 'SELECT @id:uuid', (tx, from) async {
        if (from.tableId == tableId) {
          return const Ok(null);
        }
        final target = await _openBill(tx, tableId);
        if (target == null) {
          await _seat(tx, from.billId, tableId);
          return const Ok(null);
        }
        if (target.currency != from.currency) {
          return Err(_otherCurrency);
        }
        final hasPaid = await hasPayments(tx, from.billId);
        if (hasPaid && await hasPayments(tx, target.id)) {
          return Err(_bothPaid);
        }
        final (keep, drop) = hasPaid
            ? (from.billId, target.id)
            : (target.id, from.billId);
        await tx.execute(
          Sql.named('''
UPDATE bills SET opened_at = least(opened_at,
  (SELECT opened_at FROM bills WHERE id = @drop:uuid))
WHERE id = @keep:uuid'''),
          parameters: {'keep': keep, 'drop': drop},
        );
        await tx.execute(
          Sql.named(
            'UPDATE orders SET bill_id = @keep:uuid WHERE bill_id = @drop:uuid',
          ),
          parameters: {'keep': keep, 'drop': drop},
        );
        await _remove(tx, drop, into: keep);
        await _seat(tx, keep, tableId);
        return const Ok(null);
      });

  /// Moves an order to the open bill of another table, which is new if there
  /// was none.
  Future<ApiResult<void>> moveOrder(
    String id, {
    required String tableId,
  }) => _move(
    id,
    tableId,
    billOf: 'SELECT bill_id FROM orders WHERE id = @id:uuid',
    (tx, from) async {
      if (from.tableId == tableId) {
        return const Ok(null);
      }
      final status = await tx.execute(
        Sql.named('SELECT status FROM orders WHERE id = @id:uuid FOR UPDATE'),
        parameters: {'id': id},
      );
      if (status.single.first == 'cancelled') {
        return Err(_changed);
      }
      final (:total, :paid, isWaiting: _) = await balanceOf(tx, from.billId);
      if (total - await priceOf(tx, id) < paid) {
        return Err(_paid);
      }
      // Before a new bill is opened, so that a refusal leaves no trace.
      final target = await _openBill(tx, tableId);
      if (target != null && target.currency != from.currency) {
        return Err(_otherCurrency);
      }
      final billId = await openBillOf(tx, tableId, currency: from.currency);
      await tx.execute(
        Sql.named('UPDATE orders SET bill_id = @bill:uuid WHERE id = @id:uuid'),
        parameters: {'bill': billId, 'id': id},
      );
      await _seat(tx, billId!, tableId);
      final left = await tx.execute(
        Sql.named(
          'SELECT DISTINCT status FROM orders WHERE bill_id = @bill:uuid',
        ),
        parameters: {'bill': from.billId},
      );
      if (left.every((row) => row.single == 'cancelled')) {
        // Nothing to pay stays here, so a guest who is paying pays for this.
        await _moveOnlinePayments(tx, from.billId, to: billId);
      }
      if (left.isEmpty && !await hasPayments(tx, from.billId)) {
        await _remove(tx, from.billId, into: billId);
      } else {
        await closeIfSettled(tx, from.billId);
      }
      await closeIfSettled(tx, billId);
      return const Ok(null);
    },
  );

  /// Locks both tables and the bill that [billOf] finds, and runs [move] if
  /// that is open.
  Future<ApiResult<void>> _move(
    String id,
    String tableId,
    Future<ApiResult<void>> Function(TxSession tx, _Source from) move, {
    required String billOf,
  }) async {
    if (!isUuid(id) || !isUuid(tableId)) {
      return Err(_notFound);
    }
    return await _database.runTx((tx) async {
      // From here on, nobody else moves the bill or closes it.
      await lockAllBills(tx);
      final bills = await tx.execute(
        Sql.named('''
SELECT id::text, table_id::text, currency_code, closed_at IS NULL
FROM bills WHERE id = ($billOf)'''),
        parameters: {'id': id},
      );
      if (bills.isEmpty) {
        return Err(_notFound);
      }
      final [billId, from, currency, isOpen] = bills.single;
      if (isOpen != true) {
        return Err(_changed);
      }
      if (from == null) {
        return Err(_takeaway);
      }
      // No guest orders at either table until this is done.
      final tables = await tx.execute(
        Sql.named('''
SELECT id::text FROM venue_tables WHERE id IN (@from:uuid, @to:uuid)
ORDER BY id FOR NO KEY UPDATE'''),
        parameters: {'from': from, 'to': tableId},
      );
      if (!tables.any((row) => row.single == tableId)) {
        return Err(_notFound);
      }
      await lockBill(tx, billId! as String);
      return await move(tx, (
        billId: billId as String,
        tableId: from as String,
        currency: currency! as String,
      ));
    });
  }

  static Future<({String id, String currency})?> _openBill(
    TxSession tx,
    String tableId,
  ) async {
    final rows = await tx.execute(
      Sql.named('''
SELECT id::text, currency_code FROM bills
WHERE table_id = @table:uuid AND closed_at IS NULL FOR UPDATE'''),
      parameters: {'table': tableId},
    );
    return rows.isEmpty
        ? null
        : (id: rows.single[0]! as String, currency: rows.single[1]! as String);
  }

  /// Puts a bill at a table. Its orders get the name of that table, because
  /// that is where they have to go.
  static Future<void> _seat(TxSession tx, String billId, String tableId) async {
    final parameters = {'bill': billId, 'table': tableId};
    await tx.execute(
      Sql.named(
        'UPDATE bills SET table_id = @table:uuid WHERE id = @bill:uuid',
      ),
      parameters: parameters,
    );
    await tx.execute(
      Sql.named('''
UPDATE orders SET table_name = t.name, table_zone = t.zone
FROM venue_tables t WHERE t.id = @table:uuid AND bill_id = @bill:uuid'''),
      parameters: parameters,
    );
  }

  /// Moves what guests are paying online, or paid for nothing.
  static Future<void> _moveOnlinePayments(
    TxSession tx,
    String billId, {
    required String to,
  }) => tx.execute(
    Sql.named('''
UPDATE online_payments SET bill_id = @to:uuid WHERE bill_id = @bill:uuid'''),
    parameters: {'bill': billId, 'to': to},
  );

  /// Removes a bill that has no orders and no payments any more. Those on the
  /// website go to the bill [into].
  static Future<void> _remove(
    TxSession tx,
    String billId, {
    required String into,
  }) async {
    await _moveOnlinePayments(tx, billId, to: into);
    await tx.execute(
      Sql.named('DELETE FROM bills WHERE id = @bill:uuid'),
      parameters: {'bill': billId},
    );
  }
}

typedef _Source = ({String billId, String tableId, String currency});

final _notFound = ApiError(
  code: .notFound,
  message: 'No such bill, order, or table.',
);
final _changed = ApiError(
  code: .conflict,
  message: 'This is closed or cancelled already.',
);
final _takeaway = ApiError(
  code: .conflict,
  message: 'A takeaway order has no table to move from.',
  fieldErrors: const {'bill': 'takeaway'},
);
final _otherCurrency = ApiError(
  code: .conflict,
  message: 'This table has an open bill in another currency.',
  fieldErrors: const {'bill': 'currency'},
);
final _bothPaid = ApiError(
  code: .conflict,
  message: 'Both bills have payments. Close one of them first.',
  fieldErrors: const {'payments': 'both'},
);
final _paid = ApiError(
  code: .conflict,
  message: 'Guests have already paid for this order.',
  fieldErrors: const {'payments': 'paid'},
);
