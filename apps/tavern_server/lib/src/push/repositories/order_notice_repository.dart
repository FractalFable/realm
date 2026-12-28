import 'package:postgres/postgres.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Something that a guest has to hear about their order.
typedef OrderNews = ({
  int number,
  OrderStatus status,
  String language,
  PushSubscriptionDto browser,
});

/// Keeps in Postgres which guests want to hear about their takeaway orders, and
/// what they have not heard yet.
class OrderNoticeRepository(final Pool<void> _database) {
  /// Remembers [browser] for the takeaway orders with these tokens that are not
  /// over.
  Future<void> save(
    List<List<int>> tokenHashes, {
    required PushSubscriptionDto browser,
    required GuestLanguage language,
  }) => _database.execute(
    // The lock makes it wait for whoever moves the order on. So either they see
    // the row, or the guest's app sees what they did.
    Sql.named('''
INSERT INTO order_notices (order_id, endpoint, p256dh, auth, language)
SELECT o.id, @endpoint, @p256dh, @auth, @language
FROM orders o JOIN bills b ON b.id = o.bill_id
WHERE o.token_hash = ANY(@hashes:_bytea) AND b.is_takeaway
  AND o.status NOT IN ('served', 'cancelled')
ORDER BY o.id FOR SHARE OF o
ON CONFLICT (order_id) DO UPDATE SET endpoint = excluded.endpoint,
  p256dh = excluded.p256dh, auth = excluded.auth,
  language = excluded.language'''),
    parameters: {
      'hashes': tokenHashes,
      'language': language.name,
      ...browser.toJson(),
    },
  );

  /// Forgets who wants to hear about the orders with these tokens.
  Future<void> delete(List<List<int>> tokenHashes) => _database.execute(
    // Always in the same order, so that two never wait for each other.
    Sql.named('''
DELETE FROM order_notices WHERE order_id IN (
  SELECT n.order_id FROM order_notices n JOIN orders o ON o.id = n.order_id
  WHERE o.token_hash = ANY(@hashes:_bytea)
  ORDER BY n.order_id FOR UPDATE OF n
)'''),
    parameters: {'hashes': tokenHashes},
  );

  /// Forgets a browser that no longer accepts anything at [endpoint].
  Future<void> forget(String endpoint) => _database.execute(
    Sql.named('''
DELETE FROM order_notices WHERE order_id IN (
  SELECT order_id FROM order_notices WHERE endpoint = @endpoint
  ORDER BY order_id FOR UPDATE
)'''),
    parameters: {'endpoint': endpoint},
  );

  /// Notes in [tx] that a locked order has become [status].
  static Future<void> note(TxSession tx, String orderId, OrderStatus status) =>
      switch (status) {
        .placed || .accepted => Future.value(),
        .ready || .cancelled => tx.execute(
          Sql.named('''
UPDATE order_notices SET news = @status, news_at = now()
WHERE order_id = @order:uuid'''),
          parameters: {'order': orderId, 'status': status.name},
        ),
        // The guest has it.
        .served => tx.execute(
          Sql.named('DELETE FROM order_notices WHERE order_id = @order:uuid'),
          parameters: {'order': orderId},
        ),
      };

  /// Whether an order is still what its guest is about to hear. That it is ready
  /// counts only as long as they want to hear it.
  Future<bool> isCurrent(OrderNews news) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT EXISTS (
  SELECT FROM orders o WHERE o.number = @number:int8 AND o.status = @status
    AND (o.status = 'cancelled'
      OR EXISTS (SELECT FROM order_notices n WHERE n.order_id = o.id))
)'''),
      parameters: {'number': news.number, 'status': news.status.name},
    );
    return rows.single.single! as bool;
  }

  /// Everything that guests have not heard yet. The next call does not return it
  /// again. What is older than [life] is left out, because it helps nobody.
  Future<List<OrderNews>> take({required Duration life}) =>
      _database.runTx((tx) async {
        final rows = await tx.execute(
          Sql.named('''
SELECT n.order_id::text, o.number, n.news, n.language, n.endpoint, n.p256dh,
  n.auth, n.news_at > now() - make_interval(secs => @life:int4)
FROM order_notices n JOIN orders o ON o.id = n.order_id
WHERE n.news IS NOT NULL ORDER BY n.order_id FOR UPDATE OF n'''),
          parameters: {'life': life.inSeconds},
        );
        if (rows.isEmpty) {
          return const [];
        }
        final ids = {
          'ids': [for (final row in rows) row[0]! as String],
        };
        await tx.execute(
          Sql.named('''
DELETE FROM order_notices
WHERE order_id = ANY(@ids:_text::uuid[]) AND news = 'cancelled' '''),
          parameters: ids,
        );
        await tx.execute(
          Sql.named('''
UPDATE order_notices SET news = NULL, news_at = NULL
WHERE order_id = ANY(@ids:_text::uuid[])'''),
          parameters: ids,
        );
        return [
          for (final row in rows)
            if (row[7]! as bool)
              (
                number: row[1]! as int,
                status: OrderStatus.fromName(row[2]! as String),
                language: row[3]! as String,
                browser: PushSubscriptionDto(
                  endpoint: row[4]! as String,
                  p256dh: row[5]! as String,
                  auth: row[6]! as String,
                ),
              ),
        ];
      });
}
