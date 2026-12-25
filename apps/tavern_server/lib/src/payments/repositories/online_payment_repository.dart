import 'dart:math';

import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../bills/repositories/bill_ledger.dart';

/// A payment that a guest has just started, and the code of their table, or
/// `null` for a takeaway order.
typedef NewOnlinePayment = ({String id, TableCode? tableCode});

/// A payment to ask the payment service about.
typedef UnpaidOnlinePayment = ({String id, String transactionId, Money amount});

/// Stores in Postgres what guests pay on the website.
class OnlinePaymentRepository(final Pool<void> _database) {
  /// Or a payment that arrives in between would be in one half of an answer.
  static final _oneMoment = TransactionSettings(
    isolationLevel: .repeatableRead,
    accessMode: .readOnly,
  );

  /// How long a guest has to pay after they started.
  static const validFor = Duration(minutes: 15);

  /// How many payments can start for one bill in a minute.
  static const _maxPerMinute = 6;

  /// The bill of the newest order with one of these token hashes. One that is
  /// closed can still be seen for three hours, to say that it is paid.
  Future<MyBillDto> billOf(List<List<int>> tokenHashes) =>
      _database.runTx(settings: _oneMoment, (tx) async {
        final mine = await _find(tx, tokenHashes);
        if (mine == null) {
          return const MyBillDto(null);
        }
        final (:total, :paid, isWaiting: _) = await balanceOf(tx, mine.billId);
        final last = await tx.execute(
          Sql.named('''
SELECT CASE WHEN status = 'pending' AND expires_at <= now() THEN 'failed'
  ELSE status END
FROM online_payments WHERE bill_id = @bill:uuid
ORDER BY @isDone AND status = 'paid' DESC, started_at DESC, id LIMIT 1'''),
          // Once nothing is due, an attempt that led to nothing is old news.
          parameters: {
            'bill': mine.billId,
            'isDone': !mine.isOpen || total <= paid,
          },
        );
        Money money(int units) =>
            Money(minorUnits: units, currencyCode: mine.currency);
        return MyBillDto(
          GuestBillDto(
            total: money(total),
            due: money(mine.isOpen ? max(0, total - paid) : 0),
            isTakeaway: mine.isTakeaway,
            onlinePayment: last.isEmpty
                ? null
                : .fromName(last.single.single! as String),
          ),
        );
      });

  /// Starts a payment of [amount], which has to be all that is due on the bill
  /// that [billOf] finds.
  ///
  /// A payment that the same guest started before fails, because they came back
  /// from it. While another guest at the table is paying, nobody else can.
  Future<ApiResult<NewOnlinePayment>> start(
    List<List<int>> tokenHashes,
    Money amount,
  ) => _database.runTx((tx) async {
    await lockAllBills(tx);
    final mine = await _find(tx, tokenHashes);
    if (mine == null || !mine.isOpen) {
      return Err(_otherAmount);
    }
    await lockBill(tx, mine.billId);
    final (:total, :paid, isWaiting: _) = await balanceOf(tx, mine.billId);
    if (amount !=
        Money(minorUnits: total - paid, currencyCode: mine.currency)) {
      return Err(_otherAmount);
    }
    final others = await tx.execute(
      Sql.named('''
SELECT 1 FROM online_payments
WHERE bill_id = @bill:uuid AND status = 'pending' AND expires_at > now()
  AND order_id NOT IN
    (SELECT id FROM orders WHERE token_hash = ANY(@hashes:_bytea))'''),
      parameters: {'bill': mine.billId, 'hashes': tokenHashes},
    );
    if (others.isNotEmpty) {
      return Err(_somebodyPays);
    }
    final recent = await tx.execute(
      Sql.named('''
SELECT count(*)::int4 FROM online_payments
WHERE bill_id = @bill:uuid AND started_at > now() - interval '1 minute' '''),
      parameters: {'bill': mine.billId},
    );
    if (recent.single.single! as int >= _maxPerMinute) {
      return Err(_tooMany);
    }
    // Only now, because a refusal changes nothing.
    await tx.execute(
      Sql.named('''
UPDATE online_payments SET status = 'failed'
WHERE bill_id = @bill:uuid AND status = 'pending' AND order_id IN
  (SELECT id FROM orders WHERE token_hash = ANY(@hashes:_bytea))'''),
      parameters: {'bill': mine.billId, 'hashes': tokenHashes},
    );
    final rows = await tx.execute(
      Sql.named('''
INSERT INTO online_payments
  (bill_id, order_id, table_name, table_zone, amount_minor_units, expires_at)
SELECT b.id, o.id, coalesce(t.name, o.table_name), t.zone, @amount:int8,
  now() + @seconds:int4 * interval '1 second'
FROM bills b JOIN orders o ON o.id = @order:uuid
  LEFT JOIN venue_tables t ON t.id = b.table_id
WHERE b.id = @bill:uuid
RETURNING id::text, (SELECT code FROM venue_tables t JOIN bills b
  ON b.table_id = t.id WHERE b.id = @bill:uuid)'''),
      parameters: {
        'bill': mine.billId,
        'order': mine.orderId,
        'amount': amount.minorUnits,
        'seconds': validFor.inSeconds,
      },
    );
    final [id as String, code as String?] = rows.single;
    return Ok((
      id: id,
      tableCode: code == null ? null : TableCode(value: code),
    ));
  });

  /// Remembers what the payment service calls a new payment.
  Future<void> setTransaction(String id, String transactionId) =>
      _database.execute(
        Sql.named('''
UPDATE online_payments SET transaction_id = @transaction
WHERE id = @id:uuid AND transaction_id IS NULL'''),
        parameters: {'id': id, 'transaction': transactionId},
      );

  /// Says that nobody has paid, as far as the payment service knows now.
  /// Returns whether this is news.
  Future<bool> fail(String id) async {
    final result = await _database.execute(
      Sql.named('''
UPDATE online_payments SET status = 'failed'
WHERE id = @id:uuid AND status = 'pending' '''),
      parameters: {'id': id},
    );
    return result.affectedRows > 0;
  }

  /// The unpaid payment that the service calls [transactionId], or `null`. Also
  /// an old one, because the service may be late.
  Future<UnpaidOnlinePayment?> unpaid(String transactionId) async =>
      (await _claim('p.transaction_id = @transaction', {
        'transaction': transactionId,
      })).firstOrNull;

  /// The payments of the guest with these orders that are still open. Asks
  /// every time, because they are about to pay again. One that the service has
  /// no answer about cannot stop them for longer than half an hour.
  Future<List<UnpaidOnlinePayment>> pendingOf(List<List<int>> tokenHashes) =>
      _claim(
        '''
p.status = 'pending' AND p.started_at > now() - interval '30 minutes'
AND p.order_id IN (SELECT id FROM orders WHERE token_hash = ANY(@hashes:_bytea))''',
        {'hashes': tokenHashes},
      );

  /// The newest unpaid payments of the last half hour for the bill of these
  /// orders, unless the service was asked about them a few seconds ago. Only a
  /// few, because guests can start many; [unpaidNow] finds the others.
  Future<List<UnpaidOnlinePayment>> unpaidOf(List<List<int>> tokenHashes) =>
      _claim(
        '''
p.id IN (SELECT id FROM online_payments
  WHERE started_at > now() - interval '30 minutes'
    AND status <> 'paid' AND transaction_id IS NOT NULL
    AND bill_id IN
      (SELECT bill_id FROM orders WHERE token_hash = ANY(@hashes:_bytea))
  ORDER BY started_at DESC, id LIMIT 5)
AND (p.checked_at IS NULL OR p.checked_at < now() - interval '4 seconds')''',
        {'hashes': tokenHashes},
      );

  /// The unpaid payments that it is time to ask about, in case a notification
  /// got lost: every minute at first, and then less and less often for a day.
  Future<List<UnpaidOnlinePayment>> unpaidNow() => _claim('''
p.started_at > now() - interval '1 day' AND coalesce(p.checked_at, p.started_at)
  < now() - greatest(interval '1 minute', (now() - p.started_at) / 10)''', {});

  /// Finds payments, and notes that the service is being asked about them, so
  /// that two requests at once do not both ask.
  Future<List<UnpaidOnlinePayment>> _claim(
    String where,
    Map<String, Object?> parameters,
  ) async {
    final rows = await _database.execute(
      Sql.named(
        '''
UPDATE online_payments p SET checked_at = now() FROM bills b
WHERE b.id = p.bill_id AND p.status <> 'paid' AND p.transaction_id IS NOT NULL
  AND $where
RETURNING p.id::text, p.transaction_id, p.amount_minor_units, b.currency_code''',
      ),
      parameters: parameters,
    );
    return [
      for (final [id, transaction, units, currency] in rows)
        (
          id: id! as String,
          transactionId: transaction! as String,
          amount: Money(
            minorUnits: units! as int,
            currencyCode: currency! as String,
          ),
        ),
    ];
  }

  /// Records that the payment service has the money, and closes the bill if
  /// nothing else is due. Whatever was not due any more is for staff to give
  /// back. Returns whether this is news.
  Future<bool> settle(String id) => _database.runTx((tx) async {
    await lockAllBills(tx);
    final rows = await tx.execute(
      Sql.named('''
SELECT bill_id::text, amount_minor_units FROM online_payments
WHERE id = @id:uuid AND status <> 'paid' FOR UPDATE'''),
      parameters: {'id': id},
    );
    if (rows.isEmpty) {
      return false;
    }
    final [billId as String, amount as int] = rows.single;
    final bill = await lockBill(tx, billId);
    final (:total, :paid, isWaiting: _) = await balanceOf(tx, billId);
    final counted = bill!.isOpen ? min(amount, max(0, total - paid)) : 0;
    if (counted > 0) {
      await tx.execute(
        // The key is the id in the form that keys have: 22 URL-safe characters.
        Sql.named('''
INSERT INTO payment_events (key, bill_id, method, amount_minor_units)
VALUES (rtrim(translate(encode(uuid_send(@id:uuid), 'base64'), '+/', '-_'), '='),
  @bill:uuid, 'online', @amount:int8)'''),
        parameters: {'id': id, 'bill': billId, 'amount': counted},
      );
    }
    await tx.execute(
      Sql.named('''
UPDATE online_payments
SET status = 'paid', paid_at = now(), excess_minor_units = @excess:int8
WHERE id = @id:uuid'''),
      parameters: {'id': id, 'excess': amount - counted},
    );
    if (bill.isOpen) {
      await closeIfSettled(tx, billId);
    }
    return true;
  });

  static Future<_Mine?> _find(TxSession tx, List<List<int>> tokenHashes) async {
    final rows = await tx.execute(
      Sql.named('''
SELECT o.id::text, b.id::text, b.currency_code, b.closed_at IS NULL,
  b.is_takeaway
FROM orders o JOIN bills b ON b.id = o.bill_id
WHERE o.token_hash = ANY(@hashes:_bytea) AND o.status <> 'cancelled'
  AND (b.closed_at IS NULL OR b.closed_at > now() - interval '3 hours')
ORDER BY b.closed_at IS NULL DESC, o.number DESC LIMIT 1'''),
      parameters: {'hashes': tokenHashes},
    );
    return rows.isEmpty
        ? null
        : (
            orderId: rows.single[0]! as String,
            billId: rows.single[1]! as String,
            currency: rows.single[2]! as String,
            isOpen: rows.single[3]! as bool,
            isTakeaway: rows.single[4]! as bool,
          );
  }
}

typedef _Mine = ({
  String orderId,
  String billId,
  String currency,
  bool isOpen,
  bool isTakeaway,
});

final _otherAmount = ApiError(
  code: .conflict,
  message: 'Another amount is due by now.',
  fieldErrors: const {'amount': 'due'},
);
final _tooMany = ApiError(
  code: .rateLimited,
  message: 'Too many tries to pay. Try again in a minute.',
);
final _somebodyPays = ApiError(
  code: .conflict,
  message: 'Somebody else at this table is paying right now.',
  fieldErrors: const {'payment': 'pending'},
);
