import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';
import 'bill_ledger.dart';

/// Takes something off the price of what is on a bill, in Postgres.
class BillDiscountRepository(final Pool<void> _database) {
  /// Sets the discount on lines of an open bill, and remembers that [accountId]
  /// did it. Does nothing if they all have it already.
  Future<ApiResult<void>> discount(
    DiscountBillRequest request, {
    required String accountId,
  }) async {
    final DiscountBillRequest(:billId, :percentOff, :seenTotal) = request;
    if (!isUuid(billId)) {
      return Err(_notFound);
    }
    if (!request.lines.every((line) => isUuid(line.orderId))) {
      return Err(_changed);
    }
    return await _database.runTx((tx) async {
      await lockAllBills(tx);
      final bill = await lockBill(tx, billId);
      if (bill == null) {
        return Err(_notFound);
      }
      final lines = await _read(tx, request);
      if (lines.length != request.lines.length) {
        return Err(_changed);
      }
      final changes = [
        for (final line in lines)
          if (line.percentOff != percentOff) line,
      ];
      if (changes.isEmpty) {
        return const Ok(null); // The first answer may have got lost.
      }
      if (!bill.isOpen) {
        return Err(_closed);
      }
      final (:total, :paid, isWaiting: _) = await balanceOf(tx, billId);
      if (seenTotal != Money(minorUnits: total, currencyCode: bill.currency)) {
        return Err(_changed);
      }
      int priceOf(_Line line) => priceWithPercentOff(
        Money(minorUnits: line.ordered, currencyCode: bill.currency),
        percentOff,
      ).minorUnits;
      final less = changes.fold(
        0,
        (sum, line) => sum + line.quantity * (line.price - priceOf(line)),
      );
      // Taking a discount back never makes less of a bill.
      if (less > 0 && total - less < paid) {
        return Err(_paid);
      }
      await tx.execute(
        Sql.named('''
WITH changes AS (
  SELECT * FROM unnest(@orders:_uuid, @positions:_int4, @prices:_int8)
    AS c (order_id, position, price)
), logged AS (
  INSERT INTO order_discounts (order_id, position, percent_off, quantity,
    old_price_minor_units, new_price_minor_units, account_id)
  SELECT order_id, position, @percent:int4, l.quantity,
    l.unit_price_minor_units, c.price, @account:uuid
  FROM changes c JOIN order_lines l USING (order_id, position)
)
UPDATE order_lines l SET
  unit_price_minor_units = c.price,
  percent_off = nullif(@percent:int4, 0),
  ordered_price_minor_units = CASE WHEN @percent:int4 > 0
    THEN coalesce(l.ordered_price_minor_units, l.unit_price_minor_units) END,
  -- In a happy hour it is already there, and more than that.
  full_price_minor_units = nullif(coalesce(l.full_price_minor_units,
    l.ordered_price_minor_units, l.unit_price_minor_units), c.price)
FROM changes c
WHERE l.order_id = c.order_id AND l.position = c.position'''),
        parameters: {
          'orders': [for (final line in changes) line.orderId],
          'positions': [for (final line in changes) line.position],
          'prices': [for (final line in changes) priceOf(line)],
          'percent': percentOff,
          'account': accountId,
        },
      );
      await closeIfSettled(tx, billId);
      return const Ok(null);
    });
  }

  /// The lines of [request] that are on its bill and count.
  static Future<List<_Line>> _read(
    TxSession tx,
    DiscountBillRequest request,
  ) async {
    final rows = await tx.execute(
      Sql.named('''
SELECT l.order_id::text, l.position, l.quantity, l.unit_price_minor_units,
  coalesce(l.ordered_price_minor_units, l.unit_price_minor_units),
  coalesce(l.percent_off, 0)
FROM unnest(@orders:_uuid, @positions:_int4) AS wanted (order_id, position)
JOIN order_lines l USING (order_id, position)
JOIN orders o ON o.id = l.order_id
WHERE o.bill_id = @bill:uuid AND o.status <> 'cancelled'
FOR UPDATE OF l'''),
      parameters: {
        'orders': [for (final line in request.lines) line.orderId],
        'positions': [for (final line in request.lines) line.position],
        'bill': request.billId,
      },
    );
    return [
      for (final [orderId, position, quantity, price, ordered, percentOff]
          in rows)
        (
          orderId: orderId! as String,
          position: position! as int,
          quantity: quantity! as int,
          price: price! as int,
          ordered: ordered! as int,
          percentOff: percentOff! as int,
        ),
    ];
  }
}

/// A line of an order, with what one piece costs now and what it cost when it
/// was ordered, in minor units.
typedef _Line = ({
  String orderId,
  int position,
  int quantity,
  int price,
  int ordered,
  int percentOff,
});

final _notFound = ApiError(
  code: .notFound,
  message: 'No such bill.',
  fieldErrors: const {'bill': 'unknown'},
);
final _changed = ApiError(
  code: .conflict,
  message: 'The bill has changed since then.',
  fieldErrors: const {'items': 'changed'},
);
final _closed = ApiError(
  code: .conflict,
  message: 'The bill is paid. Give money back instead.',
  fieldErrors: const {'bill': 'closed'},
);
final _paid = ApiError(
  code: .conflict,
  message: 'Guests have already paid more than that.',
  fieldErrors: const {'payments': 'paid'},
);
