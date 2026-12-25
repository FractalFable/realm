import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

import 'bill_ledger.dart';

/// Undoes payments in Postgres.
class PaymentUndoRepository(final Pool<void> _database) {
  /// Notes that the payment [id] never happened, and opens its bill again if
  /// that was closed. Does nothing if somebody has already.
  Future<ApiResult<void>> undo(int id, {required String accountId}) =>
      _database.runTx((tx) async {
        await lockAllBills(tx);
        final payments = await tx.execute(
          Sql.named('''
SELECT p.bill_id::text, p.method,
  EXISTS (SELECT FROM payment_events u WHERE u.payment_id = p.id
    AND u.kind = 'undo'),
  EXISTS (SELECT FROM payment_events r WHERE r.bill_id = p.bill_id
    AND r.kind = 'refund'),
  EXISTS (SELECT FROM cash_report_payments c WHERE c.payment_id = p.id)
FROM payment_events p WHERE p.kind = 'payment' AND p.id = @id:int8'''),
          parameters: {'id': id},
        );
        if (payments.isEmpty) {
          return Err(_noPayment);
        }
        final [
          billId as String,
          method,
          isUndone as bool,
          hasRefunds as bool,
          isCounted as bool,
        ] = payments.single;
        if (isUndone) {
          return const Ok(null);
        }
        final refusal = switch (method) {
          'online' => _refused('payment', 'online'),
          // Its new receipt would no longer match what staff corrected.
          _ when hasRefunds => _refused('payment', 'refunded'),
          _ when isCounted => _refused('payment', 'counted'),
          _ => await _reopen(tx, billId),
        };
        if (refusal != null) {
          return Err(refusal);
        }
        await tx.execute(
          Sql.named('''
INSERT INTO payment_events
  (key, bill_id, method, amount_minor_units, account_id, kind, payment_id)
SELECT @key, bill_id, method, -amount_minor_units, @account:uuid, 'undo', id
FROM payment_events WHERE id = @id:int8'''),
          parameters: {
            'key': PaymentKey.random().value,
            'account': accountId,
            'id': id,
          },
        );
        // Only an older server could take so much that nothing is due even now.
        await closeIfSettled(tx, billId);
        return const Ok(null);
      });

  /// Opens a bill, unless it is open. Returns why that cannot be, or `null`.
  static Future<ApiError?> _reopen(TxSession tx, String billId) async {
    final parameters = {'bill': billId};
    // As for guests who order: first the table, then its bill.
    final tables = await tx.execute(
      Sql.named('''
SELECT closed_at IS NULL, t.id::text, b.is_takeaway
FROM bills b LEFT JOIN venue_tables t ON t.id = b.table_id
WHERE b.id = @bill:uuid'''),
      parameters: parameters,
    );
    final [isOpen as bool, tableId as String?, isTakeaway as bool] =
        tables.single;
    if (isOpen) {
      await lockBill(tx, billId);
      return null;
    }
    // A takeaway bill has no table that could be gone or taken.
    if (!isTakeaway) {
      final refusal = await _claimTable(tx, tableId);
      if (refusal != null) {
        return refusal;
      }
    }
    await lockBill(tx, billId);
    if (!await _dropReceipt(tx, billId)) {
      return _refused('receipt', 'pending');
    }
    await tx.execute(
      Sql.named('UPDATE bills SET closed_at = NULL WHERE id = @bill:uuid'),
      parameters: parameters,
    );
    return null;
  }

  /// Locks the table of a closed bill. Returns why that cannot have its bill
  /// back, or `null`.
  static Future<ApiError?> _claimTable(TxSession tx, String? tableId) async {
    final locked = await tx.execute(
      Sql.named(
        'SELECT 1 FROM venue_tables WHERE id = @table:uuid FOR NO KEY UPDATE',
      ),
      parameters: {'table': tableId},
    );
    if (locked.isEmpty) {
      return _refused('table', 'gone');
    }
    final others = await tx.execute(
      Sql.named(
        'SELECT 1 FROM bills WHERE table_id = @table:uuid AND closed_at IS NULL',
      ),
      parameters: {'table': tableId},
    );
    return others.isEmpty ? null : _refused('table', 'taken');
  }

  /// Makes room for the receipt that a bill gets when it closes again. If there
  /// is one in the till, staff have to cancel it there. Returns `false` without
  /// doing anything while that is not clear.
  ///
  /// A worker that has the receipt just now finds it gone before it sends it.
  static Future<bool> _dropReceipt(TxSession tx, String billId) async {
    final parameters = {'bill': billId};
    final receipts = await tx.execute(
      Sql.named('''
SELECT status, problem FROM fiscal_receipts
WHERE bill_id = @bill:uuid FOR UPDATE'''),
      parameters: parameters,
    );
    if (receipts.isEmpty) {
      return true;
    }
    final [status, problem] = receipts.single;
    switch (FiscalStatus.fromName(status! as String)) {
      case .sending || .created:
        return false;
      case .stopped when problem == FiscalProblem.unclear.name:
        return false;
      case .queued || .stopped:
        break;
      case .issued || .byHand:
        await tx.execute(
          Sql.named('''
INSERT INTO fiscal_corrections
  (bill_id, kind, amount_minor_units, till_id, issuer_code, office_code,
    accepted_at)
SELECT bill_id, 'undo',
  (SELECT sum(amount_minor_units) FROM payment_events p
   WHERE p.bill_id = r.bill_id AND p.kind <> 'refund'),
  till_id, issuer_code, office_code, coalesce(accepted_at, finished_at)
FROM fiscal_receipts r WHERE bill_id = @bill:uuid'''),
          parameters: parameters,
        );
    }
    await tx.execute(
      Sql.named('DELETE FROM fiscal_receipts WHERE bill_id = @bill:uuid'),
      parameters: parameters,
    );
    return true;
  }
}

final _noPayment = ApiError(
  code: .notFound,
  message: 'No such payment.',
  fieldErrors: const {'payment': 'unknown'},
);

ApiError _refused(String field, String reason) => ApiError(
  code: .conflict,
  message: 'This payment cannot be undone now.',
  fieldErrors: {field: reason},
);
