import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';
import '../../orders/repositories/order_repository.dart';

/// Reads from the orders in Postgres what each station has to make.
class TicketRepository(final Pool<void> _database) {
  /// The parts of placed and accepted orders that are not finished, oldest
  /// first.
  Future<TicketListDto> open() async {
    // One statement, so a ticket never comes without its lines.
    final rows = await _database.execute('''
SELECT o.id::text, o.number, l.station, o.table_name::text,
  o.table_zone::text, o.placed_at, o.note::text, l.name, l.quantity,
  l.item_id::text, EXISTS (SELECT 1 FROM recipes r WHERE r.item_id = l.item_id),
  l.options, b.is_takeaway
FROM orders o
JOIN bills b ON b.id = o.bill_id
JOIN order_lines l ON l.order_id = o.id
WHERE o.status NOT IN ('served', 'cancelled') -- For the index.
  AND o.status <> 'ready'
  AND NOT EXISTS (SELECT 1 FROM order_finished_parts f
    WHERE f.order_id = o.id AND f.station = l.station)
ORDER BY o.placed_at, o.number, l.station, l.position''');
    final parts = <(Object?, Object?), List<ResultRow>>{};
    for (final row in rows) {
      (parts[(row[0], row[2])] ??= []).add(row);
    }
    return TicketListDto([
      for (final MapEntry(key: _, value: rows) in parts.entries) _ticket(rows),
    ]);
  }

  static TicketDto _ticket(List<ResultRow> rows) {
    final first = rows.first;
    return TicketDto(
      orderId: first[0]! as String,
      number: first[1]! as int,
      station: .fromName(first[2]! as String),
      table: GuestTableDto(
        name: first[3]! as String,
        zone: first[4] as String?,
        isTakeaway: first[12]! as bool,
      ),
      placedAt: first[5]! as DateTime,
      note: first[6] as String?,
      lines: [
        for (final row in rows)
          TicketLineDto(
            itemId: row[9]! as String,
            name: LocalizedText.fromJson(row[7]! as Map<String, Object?>),
            quantity: row[8]! as int,
            hasRecipe: row[10]! as bool,
            options: optionNames(row[11]),
          ),
      ],
    );
  }

  /// Notes that [station] has made its part of an order, and that [accountId]
  /// said so. The last part makes the order ready.
  ///
  /// It locks nothing but the order, and an order that is not final changes no
  /// bill, so it needs no lock on the bills.
  Future<ApiResult<void>> finish(
    String orderId,
    PrepStation station, {
    required String accountId,
  }) async {
    if (!isUuid(orderId)) {
      return Err(_notFound);
    }
    return await _database.runTx((tx) async {
      final orders = await tx.execute(
        Sql.named('SELECT status FROM orders WHERE id = @id:uuid FOR UPDATE'),
        parameters: {'id': orderId},
      );
      if (orders.isEmpty) {
        return Err(_notFound);
      }
      final now = OrderStatus.fromName(orders.single.first! as String);
      // Only read here: whoever changes these has the lock on the order.
      final parts = await tx.execute(
        Sql.named('''
SELECT DISTINCT l.station, f.station IS NOT NULL
FROM order_lines l
LEFT JOIN order_finished_parts f
  ON f.order_id = l.order_id AND f.station = l.station
WHERE l.order_id = @id:uuid'''),
        parameters: {'id': orderId},
      );
      final isFinished = {
        for (final row in parts) row[0]! as String: row[1]! as bool,
      };
      switch (isFinished[station.name]) {
        case null:
          return Err(_notFound);
        case true:
          return const Ok(null); // The first answer may have got lost.
        case false when !now.canBecome(.ready):
          return Err(_tooLate);
        case false:
      }
      await tx.execute(
        Sql.named('''
INSERT INTO order_finished_parts (order_id, station, account_id)
VALUES (@id:uuid, @station:text, @account:uuid)'''),
        parameters: {
          'id': orderId,
          'station': station.name,
          'account': accountId,
        },
      );
      final isLast = isFinished.values.where((done) => !done).length == 1;
      final next = isLast ? OrderStatus.ready : OrderStatus.accepted;
      if (now.canBecome(next)) {
        await OrderRepository.saveStatus(
          tx,
          orderId,
          next,
          accountId: accountId,
        );
      }
      return const Ok(null);
    });
  }
}

final _notFound = ApiError(
  code: .notFound,
  message: 'This station has nothing to make for such an order.',
);
final _tooLate = ApiError(
  code: .conflict,
  message: 'The order is cancelled, or ready already.',
);
