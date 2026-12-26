import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../bills/repositories/bill_ledger.dart';
import '../../db/uuid.dart';
import '../../stock/repositories/stock_ledger.dart';
import 'order_repository.dart';

/// Takes things off orders in Postgres.
class OrderRemovalRepository(final Pool<void> _database) {
  /// Takes something off an order, and remembers that [accountId] did it. Does
  /// nothing if the same person has already done just that.
  Future<ApiResult<void>> remove(
    RemoveOrderItemRequest request, {
    required String accountId,
  }) async {
    final RemoveOrderItemRequest(:orderId, :position, :quantity, :seen) =
        request;
    if (!isUuid(orderId)) {
      return Err(_notFound);
    }
    return await _database.runTx((tx) async {
      await lockAllBills(tx);
      final orders = await tx.execute(
        Sql.named('''
SELECT status, bill_id::text FROM orders WHERE id = @id:uuid FOR UPDATE'''),
        parameters: {'id': orderId},
      );
      if (orders.isEmpty) {
        return Err(_notFound);
      }
      final status = OrderStatus.fromName(orders.single[0]! as String);
      final billId = orders.single[1]! as String;
      final line = {'order': orderId, 'position': position};
      final known = await tx.execute(
        Sql.named('''
SELECT quantity, account_id::text FROM order_removals
WHERE order_id = @order:uuid AND position = @position:int4
  AND seen = @seen:int4'''),
        parameters: {...line, 'seen': seen},
      );
      if (known.isNotEmpty) {
        final [removed, by] = known.single;
        // The first answer may have got lost.
        return removed == quantity && by == accountId
            ? const Ok(null)
            : Err(_changed);
      }
      final lines = await tx.execute(
        Sql.named('''
SELECT quantity, unit_price_minor_units,
  (SELECT count(*) FROM order_lines WHERE order_id = @order:uuid)::int4
FROM order_lines WHERE order_id = @order:uuid AND position = @position:int4'''),
        parameters: line,
      );
      if (status == .cancelled || lines.isEmpty || lines.single.first != seen) {
        return Err(_changed);
      }
      final [_, unitPrice as int, lineCount as int] = lines.single;
      final bill = await lockBill(tx, billId);
      if (!bill!.isOpen) {
        return Err(_closed);
      }
      final (:total, :paid, isWaiting: _) = await balanceOf(tx, billId);
      if (total - quantity * unitPrice < paid) {
        return Err(_paid);
      }
      await tx.execute(
        Sql.named('''
INSERT INTO order_removals (order_id, position, seen, quantity, item_id, name,
  unit_price_minor_units, options, account_id)
SELECT order_id, position, quantity, @quantity:int4, item_id, name,
  unit_price_minor_units, options, @account:uuid
FROM order_lines WHERE order_id = @order:uuid AND position = @position:int4'''),
        parameters: {...line, 'quantity': quantity, 'account': accountId},
      );
      final isLast = quantity == seen && lineCount == 1;
      // Cancelling gives back the rest, but nothing once any station has made
      // its part. This line's station may not have.
      if (!isLast || await isPartlyMade(tx, orderId)) {
        await returnStockOfLine(
          tx,
          orderId,
          position: position,
          quantity: quantity,
          accountId: accountId,
        );
      }
      if (isLast) {
        // The line stays, because an order without any says nothing.
        await OrderRepository.saveStatus(
          tx,
          orderId,
          .cancelled,
          accountId: accountId,
        );
      } else {
        await _shorten(tx, orderId, position, to: seen - quantity);
        if (status.canBecome(.ready) && await _isMade(tx, orderId)) {
          await OrderRepository.saveStatus(
            tx,
            orderId,
            .ready,
            accountId: accountId,
          );
        }
      }
      await closeIfSettled(tx, billId);
      return const Ok(null);
    });
  }

  static Future<void> _shorten(
    TxSession tx,
    String orderId,
    int position, {
    required int to,
  }) => tx.execute(
    Sql.named('''
${to == 0 ? 'DELETE FROM order_lines' : 'UPDATE order_lines SET quantity = $to'}
WHERE order_id = @order:uuid AND position = @position:int4'''),
    parameters: {'order': orderId, 'position': position},
  );

  /// Whether every station that has something in the order has made its part.
  static Future<bool> _isMade(TxSession tx, String orderId) async {
    final rows = await tx.execute(
      Sql.named('''
SELECT NOT EXISTS (
  SELECT FROM order_lines l WHERE order_id = @order:uuid AND NOT EXISTS (
    SELECT FROM order_finished_parts f
    WHERE f.order_id = l.order_id AND f.station = l.station
  )
)'''),
      parameters: {'order': orderId},
    );
    return rows.single.single! as bool;
  }
}

final _notFound = ApiError(code: .notFound, message: 'No such order.');
final _changed = ApiError(
  code: .conflict,
  message: 'The order has changed since then.',
  fieldErrors: const {'items': 'changed'},
);
final _closed = ApiError(
  code: .conflict,
  message: 'The bill is paid. Give the money back instead.',
  fieldErrors: const {'bill': 'closed'},
);
final _paid = ApiError(
  code: .conflict,
  message: 'Guests have already paid for this.',
  fieldErrors: const {'payments': 'paid'},
);
