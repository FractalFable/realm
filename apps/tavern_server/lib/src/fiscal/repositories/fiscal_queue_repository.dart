import 'package:postgres/postgres.dart';
import 'package:tavern_core/tavern_core.dart';

import '../../bills/repositories/bill_ledger.dart';
import '../fiscal_receipt.dart';
import '../pos_fiscal_provider.dart';

/// What a bill needs from the till, or why it cannot have it.
typedef SaleOrProblem = ({
  FiscalSale? sale,
  FiscalProblem? problem,
  String? detail,
});

/// Hands out the fiscal receipts that are due, and notes how far they are.
///
/// A step only counts while its worker's claim does. One that comes late, after
/// staff or another worker have taken over, changes nothing.
class FiscalQueueRepository(final Pool<void> _database) {
  /// How long a worker has for a receipt. Longer than the till can take.
  static const lease = Duration(minutes: 10);

  /// Stops the receipts whose worker went away while the till may have been
  /// listening. Returns whether there were any.
  Future<bool> stopLost() async {
    final result = await _database.execute('''
UPDATE fiscal_receipts SET status = 'stopped', problem = 'unclear'
WHERE status = 'sending' AND next_attempt_at <= now()''');
    return result.affectedRows > 0;
  }

  /// The next receipt that is due, which nobody else gets during the [lease].
  Future<ClaimedReceipt?> claim() async {
    final rows = await _database.execute(
      Sql.named('''
UPDATE fiscal_receipts
SET attempts = attempts + 1,
  next_attempt_at = now() + @lease::int4 * interval '1 second'
WHERE bill_id = (
  SELECT bill_id FROM fiscal_receipts
  WHERE status IN ('queued', 'created') AND next_attempt_at <= now()
  ORDER BY next_attempt_at LIMIT 1 FOR UPDATE SKIP LOCKED
)
RETURNING bill_id::text, status, attempts, till_id, next_attempt_at'''),
      parameters: {'lease': lease.inSeconds},
    );
    if (rows.isEmpty) {
      return null;
    }
    final [billId, status, attempts, tillId, until] = rows.single;
    return (
      billId: billId! as String,
      status: FiscalStatus.fromName(status! as String),
      attempts: attempts! as int,
      tillId: tillId as String?,
      leasedUntil: until! as DateTime,
    );
  }

  /// What the till has to know about a closed bill.
  Future<SaleOrProblem> sale(String billId) => _database.runTx(
    settings: TransactionSettings(
      isolationLevel: .repeatableRead,
      accessMode: .readOnly,
    ),
    (tx) async {
      final parameters = {'bill': billId};
      final bills = await tx.execute(
        Sql.named('''
SELECT b.currency_code, s.cash_method_id, s.card_method_id, s.online_method_id,
  -- The name of a guest is nothing for the till.
  (SELECT CASE WHEN b.is_takeaway THEN '#' || number
     ELSE concat_ws(' ', table_zone::text, table_name::text) END FROM orders
   WHERE bill_id = b.id ORDER BY number DESC LIMIT 1)
FROM bills b, fiscal_settings s WHERE b.id = @bill:uuid'''),
        parameters: parameters,
      );
      final [currency, cash, card, online, table] = bills.single;
      if (cash == null || card == null) {
        return (
          sale: null,
          problem: FiscalProblem.credentials,
          detail: 'The ways to pay are not set up.',
        );
      }
      // One amount for each id, because an admin can choose the same one twice.
      final amounts = <String, int>{};
      for (final row in await tx.execute(
        // Without refunds, because the receipt is about the whole sale.
        Sql.named('''
SELECT method, sum(amount_minor_units)::int8 FROM payment_events p
WHERE bill_id = @bill:uuid AND kind = 'payment' AND $isNotUndone
GROUP BY method ORDER BY method'''),
        parameters: parameters,
      )) {
        final methodId = switch (row[0]) {
          'cash' => cash,
          'card' => card,
          'online' => online,
          _ => null,
        };
        if (methodId == null) {
          return (
            sale: null,
            problem: FiscalProblem.mixedPayment,
            detail: null,
          );
        }
        amounts.update(
          methodId as String,
          (amount) => amount + (row[1]! as int),
          ifAbsent: () => row[1]! as int,
        );
      }
      final lines = <FiscalLine>[];
      final unknown = <String>{};
      for (final row in await tx.execute(
        // What cost nothing does not belong on a receipt. An order that was
        // cancelled after a refund does: guests had paid for it, and staff
        // correct the refund in the till. Refunds are only for closed bills.
        Sql.named('''
SELECT l.item_id::text, a.article_id, sum(l.quantity)::int4,
  l.unit_price_minor_units
FROM orders o JOIN order_lines l ON l.order_id = o.id
LEFT JOIN fiscal_articles a ON a.item_id = l.item_id
WHERE o.bill_id = @bill:uuid
  AND (o.status <> 'cancelled' OR EXISTS (
    SELECT FROM order_status_changes c
    JOIN payment_events r ON r.bill_id = o.bill_id AND r.kind = 'refund'
    WHERE c.order_id = o.id AND c.status = 'cancelled'
      AND c.changed_at > r.recorded_at
  ))
  AND l.unit_price_minor_units > 0
GROUP BY l.item_id, a.article_id, l.unit_price_minor_units
ORDER BY min(o.number), min(l.position)'''),
        parameters: parameters,
      )) {
        if (row[1] case final String articleId) {
          lines.add((
            articleId: articleId,
            quantity: row[2]! as int,
            unitPrice: row[3]! as int,
          ));
        } else {
          unknown.add(row[0]! as String);
        }
      }
      if (unknown.isNotEmpty) {
        return (
          sale: null,
          problem: FiscalProblem.articles,
          detail: _shortened(unknown.join(', ')),
        );
      }
      final total = lines.fold(0, (sum, line) => sum + line.total);
      if (lines.isEmpty || total != amounts.values.fold(0, (s, a) => s + a)) {
        // Only an older server could take more than the price.
        return (
          sale: null,
          problem: FiscalProblem.refused,
          detail: 'The payments do not add up to the price.',
        );
      }
      return (
        sale: FiscalSale(
          name: _shortened(table! as String)!,
          reference: 'Tavern ${billId.substring(0, 8)}',
          currencyCode: currency! as String,
          lines: lines,
          payments: [
            for (final MapEntry(:key, :value) in amounts.entries)
              (methodId: key, amount: value),
          ],
        ),
        problem: null,
        detail: null,
      );
    },
  );

  /// Notes that the till is about to hear of the sale, and starts the [lease]
  /// again. Send it only with the claim that this returns.
  Future<ClaimedReceipt?> startSending(ClaimedReceipt claim) async {
    final rows = await _update(
      claim,
      from: const {FiscalStatus.queued},
      "status = 'sending', problem = NULL, problem_detail = NULL, "
      "next_attempt_at = now() + @lease::int4 * interval '1 second'",
      parameters: {'lease': lease.inSeconds},
    );
    return rows.isEmpty
        ? null
        : (
            billId: claim.billId,
            status: FiscalStatus.sending,
            attempts: claim.attempts,
            tillId: null,
            leasedUntil: rows.single.single! as DateTime,
          );
  }

  /// Notes that the till has the sale as [tillId], also if [stopLost] has given
  /// up on it. Returns whether that is noted now. Asking again is harmless.
  Future<bool> created(ClaimedReceipt claim, String tillId) async {
    final rows = await _update(
      claim,
      from: const {FiscalStatus.sending, FiscalStatus.stopped},
      "status = 'created', till_id = @till, accepted_at = now(), attempts = 0, "
      'problem = NULL, problem_detail = NULL, next_attempt_at = now()',
      parameters: {'till': tillId},
    );
    if (rows.isNotEmpty) {
      return true;
    }
    final known = await _database.execute(
      Sql.named(
        'SELECT 1 FROM fiscal_receipts '
        'WHERE bill_id = @bill:uuid AND till_id = @till',
      ),
      parameters: {'bill': claim.billId, 'till': tillId},
    );
    return known.isNotEmpty;
  }

  /// Notes that the receipt is complete.
  Future<void> issued(ClaimedReceipt claim, FiscalCodes codes) => _update(
    claim,
    from: const {FiscalStatus.created},
    "status = 'issued', issuer_code = @issuer, office_code = @office, "
    'problem = NULL, problem_detail = NULL, finished_at = now()',
    parameters: {'issuer': codes.issuer, 'office': codes.office},
  );

  /// Tries again after [delay]. The till must not have the sale, or it must
  /// have an id for it.
  Future<void> postpone(
    ClaimedReceipt claim, {
    required Duration delay,
    required FiscalProblem? problem,
    String? detail,
  }) => _update(
    claim,
    from: const {
      FiscalStatus.queued,
      FiscalStatus.sending,
      FiscalStatus.created,
    },
    "status = CASE status WHEN 'sending' THEN 'queued' ELSE status END, "
    'problem = @problem, problem_detail = @detail, '
    "next_attempt_at = now() + @delay::int4 * interval '1 second'",
    parameters: {
      'problem': problem?.name,
      'detail': _shortened(detail),
      'delay': delay.inSeconds,
    },
  );

  /// Waits for staff.
  Future<void> stop(
    ClaimedReceipt claim,
    FiscalProblem problem,
    String? detail,
  ) => _update(
    claim,
    from: const {FiscalStatus.queued, FiscalStatus.sending},
    "status = 'stopped', problem = @problem, problem_detail = @detail",
    parameters: {'problem': problem.name, 'detail': _shortened(detail)},
  );

  /// Changes the receipt while [claim] holds. Gives the new lease, or no row.
  Future<Result> _update(
    ClaimedReceipt claim,
    String changes, {
    required Set<FiscalStatus> from,
    required Map<String, Object?> parameters,
  }) => _database.execute(
    Sql.named('''
UPDATE fiscal_receipts SET $changes
WHERE bill_id = @bill:uuid AND status = ANY(@from:_text)
  AND next_attempt_at = @until:timestamptz
RETURNING next_attempt_at'''),
    parameters: {
      ...parameters,
      'bill': claim.billId,
      'until': claim.leasedUntil,
      'from': [for (final status in from) status.name],
    },
  );

  static String? _shortened(String? text) => text == null || text.isEmpty
      ? null
      : String.fromCharCodes(text.runes.take(300));
}
