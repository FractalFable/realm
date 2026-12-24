import 'package:postgres/postgres.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../bills/repositories/bill_ledger.dart';

/// Adds up orders and payments in Postgres. It changes nothing.
class StatisticsRepository(final Pool<void> _database) {
  /// How many items the answer lists for each currency.
  static const maxItems = 20;

  // The last row is only the end of the last day, so nothing is in it.
  static const _days = '''
days AS (
  SELECT n - 1 AS day, starts_at, lead(starts_at) OVER (ORDER BY n) AS ends_at
  FROM unnest(@starts:_timestamptz) WITH ORDINALITY AS d (starts_at, n)
)''';

  // The first two conditions spare the join most of an old venue's orders.
  static const _sold = '''
sold AS (
  SELECT o.id, o.placed_at, b.currency_code, d.day,
    -- With a clock change, the last hour can take 2 hours.
    least(floor(extract(epoch FROM o.placed_at - d.starts_at) / 3600), 23)::int4
      AS hour
  FROM orders o
  JOIN bills b ON b.id = o.bill_id
  JOIN days d ON o.placed_at >= d.starts_at AND o.placed_at < d.ends_at
  WHERE o.placed_at >= @first:timestamptz AND o.placed_at < @end:timestamptz
    AND o.status <> 'cancelled'
)''';

  /// What was sold and paid during the days of [request], all as it was at one
  /// moment.
  Future<SalesStatisticsDto> sales(SalesStatisticsRequest request) {
    final starts = request.dayStarts;
    final between = {'first': starts.first, 'end': starts.last};
    return _database.runTx(
      settings: TransactionSettings(
        isolationLevel: .repeatableRead,
        accessMode: .readOnly,
      ),
      (tx) async {
        final found = <String, _Sales>{};
        _Sales of(Object? currency) =>
            found[currency! as String] ??= _Sales(starts.length - 1);

        for (final row in await tx.execute(
          Sql.named('''
WITH $_days, $_sold
SELECT currency_code, day::int4, hour, count(*)::int8, sum(
  (SELECT coalesce(sum(quantity * unit_price_minor_units), 0)
   FROM order_lines WHERE order_id = sold.id)
)::int8
FROM sold GROUP BY currency_code, day, hour'''),
          parameters: {'starts': starts, ...between},
        )) {
          final [currency, day as int, hour as int, orders as int, sum as int] =
              row;
          final sales = SalesDto(amount: sum, orders: orders);
          final _Sales(:days, :hours) = of(currency);
          days[day] += sales;
          hours[hour] += sales;
        }

        for (final row in await tx.execute(
          Sql.named('''
WITH $_days, $_sold, items AS (
  SELECT currency_code, l.item_id::text AS id,
    (array_agg(l.name::jsonb ORDER BY sold.placed_at DESC, sold.id, l.position)
    )[1] AS name,
    sum(l.quantity)::int8 AS quantity,
    sum(l.quantity * l.unit_price_minor_units)::int8 AS amount
  FROM sold JOIN order_lines l ON l.order_id = sold.id
  GROUP BY currency_code, l.item_id
), ranked AS (
  SELECT *, row_number() OVER (
    PARTITION BY currency_code ORDER BY amount DESC, quantity DESC, id
  ) AS rank
  FROM items
)
SELECT currency_code, id, name, quantity, amount FROM ranked
WHERE rank <= $maxItems ORDER BY rank'''),
          parameters: {'starts': starts, ...between},
        )) {
          of(row.first).items.add(
            ItemSalesDto(
              itemId: row[1]! as String,
              name: LocalizedText.fromJson(row[2]! as Map<String, Object?>),
              quantity: row[3]! as int,
              amount: row[4]! as int,
            ),
          );
        }

        for (final row in await tx.execute(
          Sql.named('''
SELECT currency_code, method, kind = 'refund', abs(sum(amount_minor_units))::int8
FROM payment_events p JOIN bills b ON b.id = p.bill_id
WHERE recorded_at >= @first:timestamptz AND recorded_at < @end:timestamptz
  AND $isNotUndone
GROUP BY currency_code, method, kind ORDER BY method'''),
          parameters: between,
        )) {
          final _Sales(:payments, :refunds) = of(row.first);
          final isRefund = row[2]! as bool;
          (isRefund ? refunds : payments)[.fromName(row[1]! as String)] =
              row[3]! as int;
        }

        return SalesStatisticsDto([
          for (final currency in found.keys.toList()..sort())
            CurrencySalesDto(
              currencyCode: currency,
              days: found[currency]!.days,
              hours: found[currency]!.hours,
              items: found[currency]!.items,
              payments: found[currency]!.payments,
              refunds: found[currency]!.refunds,
            ),
        ]);
      },
    );
  }
}

/// The sums of one currency while they are being collected.
class _Sales(int dayCount) {
  final List<SalesDto> days = List.filled(dayCount, .none);
  final List<SalesDto> hours = List.filled(24, .none);
  final List<ItemSalesDto> items = [];
  final Map<PaymentMethod, int> payments = {};
  final Map<PaymentMethod, int> refunds = {};
}
