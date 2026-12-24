import 'package:postgres/postgres.dart';

import 'till_reports.dart';

/// Keeps what the venue's till says it sold.
class TillSalesRepository(final Pool<void> _database) {
  /// The days from [from] to [to] that have to be read from the till [tillId],
  /// the latest first.
  ///
  /// These are the ones that were never read from it, and those from [retryFrom] on that
  /// were incomplete [retryAfter] or longer ago.
  Future<List<DateTime>> missing(
    String tillId, {
    required DateTime from,
    required DateTime to,
    required DateTime retryFrom,
    required Duration retryAfter,
  }) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT d::date
FROM generate_series(@from:date, @to:date, interval '1 day') d
LEFT JOIN till_days t ON t.day = d::date
WHERE t.day IS NULL
  OR t.till_hash <> sha256(convert_to(@till, 'UTF8'))
  OR (
    NOT t.is_complete AND t.day >= @retryFrom:date
    AND t.read_at <= now() - @retryAfter:interval
  )
ORDER BY d DESC'''),
      parameters: {
        'till': tillId,
        'from': from,
        'to': to,
        'retryFrom': retryFrom,
        'retryAfter': Interval.duration(retryAfter),
      },
    );
    return [for (final row in rows) row[0]! as DateTime];
  }

  /// Saves the [sales] of [day] from the till [tillId] instead of the ones
  /// before. Where the till had nothing to say, what is there from it stays.
  Future<void> save(String tillId, DateTime day, TillDay sales) =>
      _database.runTx((tx) async {
        await tx.execute(
          Sql.named('''
DELETE FROM till_days
WHERE day = @day:date AND till_hash <> sha256(convert_to(@till, 'UTF8'))'''),
          parameters: {'day': day, 'till': tillId},
        );
        await tx.execute(
          Sql.named('''
INSERT INTO till_days (day, till_hash, currency_code, is_complete)
VALUES (@day:date, sha256(convert_to(@till, 'UTF8')), @currency, @isComplete)
ON CONFLICT (day) DO UPDATE SET
  currency_code = excluded.currency_code, read_at = now(),
  is_complete = till_days.is_complete OR excluded.is_complete'''),
          parameters: {
            'day': day,
            'till': tillId,
            'currency': sales.currencyCode,
            'isComplete': sales.isComplete,
          },
        );
        Future<void> replace(
          String table,
          String insert,
          List<List<Object>> rows,
        ) async {
          if (rows.isEmpty) {
            return;
          }
          await tx.execute(
            Sql.named('DELETE FROM $table WHERE day = @day:date'),
            parameters: {'day': day},
          );
          for (final row in rows) {
            await tx.execute(
              Sql.named('INSERT INTO $table VALUES (@day:date, $insert)'),
              parameters: {
                'day': day,
                for (final (index, value) in row.indexed) 'v$index': value,
              },
            );
          }
        }

        await replace(
          'till_article_sales',
          '@v0, @v1, @v2:int8 / 1000.0, @v3:int8, @v4:int8',
          [
            for (final a in sales.articles)
              [a.articleId, a.name, a.thousandths, a.net, a.gross],
          ],
        );
        await replace('till_payments', '@v0, @v1, @v2:int8', [
          for (final p in sales.payments) [p.methodId, p.name, p.gross],
        ]);
        await replace('till_hours', '@v0:int4, @v1:int4, @v2:int8', [
          for (final h in sales.hours) [h.hour, h.receipts, h.gross],
        ]);
      });

  /// The latest day that the till [tillId] had sales for, or `null` before the
  /// first.
  Future<DateTime?> latestDay(String tillId) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT max(day) FROM till_days
WHERE till_hash = sha256(convert_to(@till, 'UTF8'))
  AND day IN (
    SELECT day FROM till_article_sales
    UNION ALL SELECT day FROM till_payments
    UNION ALL SELECT day FROM till_hours
  )'''),
      parameters: {'till': tillId},
    );
    return rows.single[0] as DateTime?;
  }
}
