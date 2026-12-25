import 'package:postgres/postgres.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../bills/repositories/bill_ledger.dart';
import '../../fiscal/sales/till_reports.dart';
import 'statistics_repository.dart';

/// What is in the database about some days of the till.
typedef StoredTillSales = ({
  DateTime? readAt,

  /// The days that were read, as midnight UTC.
  Set<DateTime> readDays,

  /// Those of them for which the till did not have everything.
  Set<DateTime> incompleteDays,
  List<TillSalesDto> currencies,
});

/// Adds up what the till said it sold. It changes nothing.
class TillStatisticsRepository(final Pool<void> _database) {
  // One row for each day that was read. Those that wait to be read again, from
  // the till that the venue has now, do not count.
  static const _days = '''
days AS (
  SELECT day, (day - @first:date)::int4 AS n, currency_code, is_complete
  FROM till_days WHERE day BETWEEN @first:date AND @last:date AND (
    @till::text IS NULL OR day < @rereadFrom:date
    OR till_hash = sha256(convert_to(@till, 'UTF8'))
  )
)''';

  /// What was sold during the days of [request], all as it was at one moment.
  ///
  /// From [rereadFrom] on, days from other tills than [tillId] do not count.
  /// Before it, they are the venue's history. Without a till, all days count.
  Future<StoredTillSales> sales(
    TillStatisticsRequest request, {
    required String? tillId,
    required DateTime rereadFrom,
  }) {
    final TillStatisticsRequest(:firstDay, :lastDay) = request;
    final parameters = {
      'first': firstDay,
      'last': lastDay,
      'till': tillId,
      'rereadFrom': rereadFrom,
    };
    return _database.runTx(
      settings: TransactionSettings(
        isolationLevel: .repeatableRead,
        accessMode: .readOnly,
      ),
      (tx) async {
        final readAt = await tx.execute('SELECT max(read_at) FROM till_days');
        final readDays = <DateTime>{};
        final incompleteDays = <DateTime>{};
        final found = <String, _TillSales>{};
        _TillSales of(Object? currency) => found[currency! as String] ??=
            _TillSales(lastDay.difference(firstDay).inDays + 1);

        // The reports can be of different use: a till may not know the hours.
        for (final row in await tx.execute(
          Sql.named('''
WITH $_days
SELECT day, n, currency_code, coalesce(
    (SELECT sum(gross_minor_units) FROM till_article_sales WHERE day = days.day),
    (SELECT sum(gross_minor_units) FROM till_payments WHERE day = days.day),
    (SELECT sum(gross_minor_units) FROM till_hours WHERE day = days.day)
  )::int8,
  (SELECT coalesce(sum(receipts), 0) FROM till_hours WHERE day = days.day)::int8,
  is_complete
FROM days'''),
          parameters: parameters,
        )) {
          final [
            at as DateTime,
            n as int,
            currency,
            amount,
            receipts as int,
            _,
          ] = row;
          final day = DateTime.utc(at.year, at.month, at.day);
          readDays.add(day);
          if (row.last == false) {
            incompleteDays.add(day);
          }
          if (amount is int) {
            of(currency).days[n] = SalesDto(amount: amount, orders: receipts);
          }
        }

        for (final row in await tx.execute(
          Sql.named('''
WITH $_days
SELECT currency_code, hour::int4, sum(gross_minor_units)::int8,
  sum(receipts)::int8
FROM days JOIN till_hours USING (day) GROUP BY currency_code, hour'''),
          parameters: parameters,
        )) {
          of(row[0]).hours[row[1]! as int] = SalesDto(
            amount: row[2]! as int,
            orders: row[3]! as int,
          );
        }

        for (final row in await tx.execute(
          Sql.named('''
WITH $_days, articles AS (
  SELECT currency_code, article_id,
    (array_agg(article_name ORDER BY day DESC))[1] AS name,
    (sum(quantity) * 1000)::int8 AS thousandths,
    sum(gross_minor_units)::int8 AS amount
  FROM days JOIN till_article_sales USING (day)
  GROUP BY currency_code, article_id
), ranked AS (
  SELECT *, row_number() OVER (
    PARTITION BY currency_code
    ORDER BY amount DESC, thousandths DESC, article_id
  ) AS rank
  FROM articles
)
SELECT currency_code, article_id, name, thousandths, amount FROM ranked
WHERE rank <= ${StatisticsRepository.maxItems} ORDER BY rank'''),
          parameters: parameters,
        )) {
          of(row[0]).articles.add(
            TillArticleSalesDto(
              articleId: row[1]! as String,
              name: row[2]! as String,
              thousandths: row[3]! as int,
              amount: row[4]! as int,
            ),
          );
        }

        for (final row in await tx.execute(
          Sql.named('''
WITH $_days
SELECT currency_code, (array_agg(method_name ORDER BY day DESC))[1],
  sum(gross_minor_units)::int8 AS amount
FROM days JOIN till_payments USING (day)
GROUP BY currency_code, method_id ORDER BY amount DESC, method_id'''),
          parameters: parameters,
        )) {
          of(row[0]).payments.add(
            TillPaymentsDto(name: row[1]! as String, amount: row[2]! as int),
          );
        }

        // What Tavern's bills have put into the sums above. A receipt counts on
        // the day when the till got it, also if it was cancelled later. What
        // staff have corrected in the till counts on the day when they said so.
        for (final row in await tx.execute(
          Sql.named('''
WITH $_days, changes AS (
  SELECT f.bill_id, coalesce(f.accepted_at, f.finished_at, f.queued_at) AS at,
    (SELECT coalesce(sum(p.amount_minor_units), 0) FROM payment_events p
     WHERE p.bill_id = f.bill_id AND p.kind = 'payment' AND $isNotUndone
    ) AS amount,
    1 AS receipts
  FROM fiscal_receipts f WHERE f.status IN ('created', 'issued', 'byHand')
  UNION ALL
  SELECT bill_id, accepted_at, amount_minor_units, 1
  FROM fiscal_corrections WHERE kind = 'undo' AND accepted_at IS NOT NULL
  UNION ALL
  SELECT bill_id, done_at, -amount_minor_units, 0
  FROM fiscal_corrections
  WHERE done_at IS NOT NULL AND (kind = 'refund' OR accepted_at IS NOT NULL)
)
SELECT currency_code, sum(amount)::int8, sum(receipts)::int8
FROM changes c JOIN bills b ON b.id = c.bill_id
JOIN days USING (currency_code)
WHERE days.day = (c.at AT TIME ZONE @zone)::date AND EXISTS (
  SELECT FROM till_article_sales WHERE day = days.day
  UNION ALL SELECT FROM till_payments WHERE day = days.day
  UNION ALL SELECT FROM till_hours WHERE day = days.day
)
GROUP BY currency_code'''),
          parameters: {...parameters, 'zone': tillTimeZone},
        )) {
          of(row[0]).inTavern = SalesDto(
            amount: row[1]! as int,
            orders: row[2]! as int,
          );
        }

        return (
          readAt: readAt.single.single as DateTime?,
          readDays: readDays,
          incompleteDays: incompleteDays,
          currencies: [
            for (final currency in found.keys.toList()..sort())
              TillSalesDto(
                currencyCode: currency,
                days: found[currency]!.days,
                hours: found[currency]!.hours,
                articles: found[currency]!.articles,
                payments: found[currency]!.payments,
                inTavern: found[currency]!.inTavern,
              ),
          ],
        );
      },
    );
  }
}

/// The sums of one currency while they are being collected.
class _TillSales(int dayCount) {
  final List<SalesDto> days = List.filled(dayCount, .none);
  final List<SalesDto> hours = List.filled(24, .none);
  final List<TillArticleSalesDto> articles = [];
  final List<TillPaymentsDto> payments = [];
  SalesDto inTavern = .none;
}
