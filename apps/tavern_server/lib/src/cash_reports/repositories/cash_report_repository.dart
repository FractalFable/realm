import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../bills/repositories/bill_ledger.dart';

/// Reads and adds cash reports in Postgres.
class CashReportRepository(final Pool<void> _database) {
  /// How many reports one answer has at most.
  static const pageSize = 30;

  /// The payments that no report covers yet: those that [accountId] took, and
  /// all of them.
  Future<OpenTakingsDto> open({required String accountId}) => _database.runTx(
    settings: _oneMoment,
    (tx) async => OpenTakingsDto(
      own: await _openTakings(tx, .own, accountId),
      everyone: await _openTakings(tx, .everyone, accountId),
    ),
  );

  /// Adds a report by [accountId] about the payments that they saw, or none if
  /// these are no longer the ones that wait.
  Future<ApiResult<CashReportDto>> save(
    SaveCashReportRequest request, {
    required String accountId,
  }) => _database.runTx((tx) async {
    // No payment and no other report can come in between.
    await lockAllBills(tx);
    final takings = await _openTakings(tx, request.scope, accountId);
    if (takings == null ||
        (takings.lastPaymentId, takings.cash, takings.card) !=
            (request.lastPaymentId, request.cash, request.card) ||
        takings.payments != (request.payments ?? takings.payments)) {
      return Err(_changed);
    }
    final currency = takings.currencyCode;
    final added = await tx.execute(
      Sql.named('''
INSERT INTO cash_reports (account_id, scope, currency_code,
  opening_float_minor_units, counted_minor_units, note)
VALUES (@account:uuid, @scope, @currency, @float:int8, @counted:int8,
  @note:text)
RETURNING id'''),
      parameters: {
        'account': accountId,
        'scope': request.scope.name,
        'currency': currency,
        'float': request.openingFloat.minorUnits,
        'counted': request.counted.minorUnits,
        'note': request.note,
      },
    );
    final id = added.single.first! as int;
    await tx.execute(
      Sql.named('''
INSERT INTO cash_report_payments (payment_id, report_id)
SELECT p.id, @report:int8 FROM $_openPayments
  AND currency_code = @currency'''),
      parameters: {
        'report': id,
        'currency': currency,
        ..._whose(request.scope, accountId),
      },
    );
    return Ok((await _read(tx, 'r.id = @id:int8', {'id': id})).single);
  });

  /// The newest reports with an id below [before], if it is not `null`. Only
  /// those by [accountId], unless that is `null`.
  Future<CashReportsDto> list({
    required String? accountId,
    required int? before,
  }) async {
    final reports = await _database.runTx(
      settings: _oneMoment,
      (tx) => _read(
        tx,
        '(@account:uuid IS NULL OR r.account_id = @account:uuid) '
        'AND (@before:int8 IS NULL OR r.id < @before:int8)',
        {'account': accountId, 'before': before},
      ),
    );
    return CashReportsDto(
      reports: reports.take(pageSize).toList(),
      hasMore: reports.length > pageSize,
    );
  }

  /// Every report that was handed in from [first] on and before [end], the
  /// newest first.
  Future<CashReportsDto> handedIn({
    required DateTime first,
    required DateTime end,
  }) async => CashReportsDto(
    reports: await _database.runTx(
      settings: _oneMoment,
      (tx) => _read(
        tx,
        'created_at >= @first:timestamptz AND created_at < @end:timestamptz',
        {'first': first, 'end': end},
        limit: null,
      ),
    ),
    hasMore: false,
  );

  static final _oneMoment = TransactionSettings(
    isolationLevel: .repeatableRead,
    accessMode: .readOnly,
  );

  /// Money that staff took or gave back, and no report covers, by [_whose].
  /// What somebody has undone never was in the drawer. What guests paid
  /// in any other way never goes through anybody's hands.
  static const _openPayments =
      '''
payment_events p JOIN bills b ON b.id = p.bill_id
WHERE method IN ('cash', 'card') AND $isNotUndone
  AND (@who:uuid IS NULL OR p.account_id = @who:uuid)
  AND NOT EXISTS (
    SELECT FROM cash_report_payments c WHERE c.payment_id = p.id
  )''';

  static Map<String, Object?> _whose(CashReportScope scope, String accountId) =>
      {
        'who': switch (scope) {
          .own => accountId,
          .everyone => null,
        },
      };

  /// What waits in the currency of the oldest payment.
  static Future<TakingsDto?> _openTakings(
    TxSession tx,
    CashReportScope scope,
    String accountId,
  ) async {
    final rows = await tx.execute(
      Sql.named('''
WITH open AS (
  SELECT 0 AS report_id, p.*, currency_code FROM $_openPayments
)
${_perPerson('open')}
HAVING currency_code = (SELECT currency_code FROM open ORDER BY id LIMIT 1)
$_byName'''),
      parameters: _whose(scope, accountId),
    );
    return rows.isEmpty ? null : _takings(rows);
  }

  static Future<List<CashReportDto>> _read(
    TxSession tx,
    String condition,
    Map<String, Object?> parameters, {
    int? limit = pageSize + 1,
  }) async {
    final reports = await tx.execute(
      Sql.named('''
SELECT r.id, created_at, scope, r.account_id::text, display_name::text,
  currency_code, opening_float_minor_units, counted_minor_units, note::text
FROM cash_reports r LEFT JOIN staff_profiles s ON s.account_id = r.account_id
WHERE $condition ORDER BY r.id DESC LIMIT @limit:int8'''),
      parameters: {...parameters, 'limit': limit},
    );
    final people = <int, List<ResultRow>>{};
    for (final row in await tx.execute(
      Sql.named('''
WITH covered AS (
  SELECT report_id, p.*, currency_code
  FROM cash_report_payments c JOIN payment_events p ON p.id = c.payment_id
    JOIN bills b ON b.id = p.bill_id
  WHERE report_id = ANY(@reports:_int8)
)
${_perPerson('covered')}
$_byName'''),
      parameters: {
        'reports': [for (final row in reports) row.first! as int],
      },
    )) {
      (people[row.first! as int] ??= []).add(row);
    }
    return [
      for (final [
            id as int,
            createdAt as DateTime,
            scope as String,
            accountId as String,
            displayName as String?,
            currency as String,
            float as int,
            counted as int,
            note as String?,
          ]
          in reports)
        CashReportDto(
          id: id,
          createdAt: createdAt,
          scope: .fromName(scope),
          accountId: accountId,
          displayName: displayName,
          takings: _takings(people[id]!),
          openingFloat: Money(minorUnits: float, currencyCode: currency),
          counted: Money(minorUnits: counted, currencyCode: currency),
          note: note,
        ),
    ];
  }

  /// Adds up the payments in [source] for each report, person and currency.
  static String _perPerson(String source) =>
      '''
SELECT report_id, t.account_id::text, display_name::text, currency_code,
  count(*) FILTER (WHERE kind = 'payment')::int8,
  coalesce(sum(amount_minor_units) FILTER (WHERE method = 'cash'), 0)::int8,
  coalesce(sum(amount_minor_units) FILTER (WHERE method = 'card'), 0)::int8,
  coalesce(-sum(amount_minor_units)
    FILTER (WHERE method = 'cash' AND kind = 'refund'), 0)::int8,
  coalesce(-sum(amount_minor_units)
    FILTER (WHERE method = 'card' AND kind = 'refund'), 0)::int8,
  min(recorded_at), max(recorded_at), max(t.id)
FROM $source t LEFT JOIN staff_profiles s ON s.account_id = t.account_id
GROUP BY report_id, t.account_id, display_name, currency_code''';

  static const _byName =
      'ORDER BY display_name COLLATE "und-x-icu" NULLS LAST, t.account_id';

  /// Rows of [_perPerson] for one report, in one currency.
  static TakingsDto _takings(List<ResultRow> rows) {
    DateTime time(int column, bool Function(DateTime a, DateTime b) wins) =>
        rows
            .map((row) => row[column]! as DateTime)
            .reduce((a, b) => wins(a, b) ? a : b);
    return TakingsDto(
      people: [
        for (final [
              _,
              accountId as String,
              displayName as String?,
              currency as String,
              payments as int,
              cash as int,
              card as int,
              cashBack as int,
              cardBack as int,
              ...,
            ]
            in rows)
          PersonTakingsDto(
            accountId: accountId,
            displayName: displayName,
            payments: payments,
            cash: Money(minorUnits: cash, currencyCode: currency),
            card: Money(minorUnits: card, currencyCode: currency),
            cashBack: Money(minorUnits: cashBack, currencyCode: currency),
            cardBack: Money(minorUnits: cardBack, currencyCode: currency),
          ),
      ],
      firstAt: time(9, (a, b) => a.isBefore(b)),
      lastAt: time(10, (a, b) => a.isAfter(b)),
      lastPaymentId: rows
          .map((row) => row[11]! as int)
          .reduce((a, b) => a > b ? a : b),
    );
  }
}

final _changed = ApiError(
  code: .conflict,
  message: 'The payments have changed. Count again.',
  fieldErrors: const {'payments': 'changed'},
);
