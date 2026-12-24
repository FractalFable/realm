import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'bill_ledger.dart';

/// Records in Postgres what guests get back for paid bills.
class RefundRepository(final Pool<void> _database) {
  /// Records a refund that [accountId] gave, unless it has been already. If the
  /// bill has a receipt, staff also have to correct that in the till.
  Future<ApiResult<void>> refund(
    RefundPaymentRequest request, {
    required String accountId,
  }) {
    final RefundPaymentRequest(:key, :paymentId, :method, :amount, :reason) =
        request;
    return _database.runTx((tx) async {
      await lockAllBills(tx);
      final known = await tx.execute(
        Sql.named('''
SELECT payment_id, method, -amount_minor_units, currency_code, reason
FROM payment_events JOIN bills ON bills.id = bill_id WHERE key = @key'''),
        parameters: {'key': key.value},
      );
      if (known.isNotEmpty) {
        final [id, by, units, currency, why] = known.single;
        final isSame =
            (id, by, units, currency, why) ==
            (
              paymentId,
              method.name,
              amount.minorUnits,
              amount.currencyCode,
              reason,
            );
        return isSame ? const Ok(null) : Err(_refused('key', 'taken'));
      }
      final payments = await tx.execute(
        Sql.named('''
SELECT p.bill_id::text, p.method, currency_code, closed_at IS NOT NULL,
  p.amount_minor_units + (
    SELECT coalesce(sum(amount_minor_units), 0) FROM payment_events r
    WHERE r.payment_id = p.id
  )::int8
FROM payment_events p JOIN bills b ON b.id = p.bill_id
WHERE p.id = @id:int8 AND p.kind = 'payment' AND $isNotUndone'''),
        parameters: {'id': paymentId},
      );
      if (payments.isEmpty) {
        return Err(_noPayment);
      }
      final [
        billId as String,
        paidBy as String,
        currency as String,
        isPaid as bool,
        left as int,
      ] = payments.single;
      if (!isPaid) {
        return Err(_refused('bill', 'open'));
      }
      if (!PaymentMethod.fromName(paidBy).refundMethods.contains(method)) {
        return Err(_refused('method', 'other'));
      }
      if (amount.currencyCode != currency || amount.minorUnits > left) {
        return Err(_refused('amount', 'left'));
      }
      await tx.execute(
        Sql.named('''
INSERT INTO payment_events (key, bill_id, method, amount_minor_units,
  account_id, kind, payment_id, reason)
VALUES (@key, @bill:uuid, @method, -@amount::int8, @account:uuid, 'refund',
  @id:int8, @reason)'''),
        parameters: {
          'key': key.value,
          'bill': billId,
          'method': method.name,
          'amount': amount.minorUnits,
          'account': accountId,
          'id': paymentId,
          'reason': reason,
        },
      );
      await tx.execute(
        Sql.named('''
INSERT INTO fiscal_corrections (bill_id, kind, amount_minor_units)
SELECT bill_id, 'refund', @amount:int8 FROM fiscal_receipts
WHERE bill_id = @bill:uuid'''),
        parameters: {'bill': billId, 'amount': amount.minorUnits},
      );
      return const Ok(null);
    });
  }
}

final _noPayment = ApiError(
  code: .notFound,
  message: 'No such payment.',
  fieldErrors: const {'payment': 'unknown'},
);

ApiError _refused(String field, String reason) => ApiError(
  code: .conflict,
  message: 'This money cannot be given back like that.',
  fieldErrors: {field: reason},
);
