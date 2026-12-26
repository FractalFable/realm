import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../activity/staff_changes.dart';
import '../../db/uuid.dart';

/// What staff see and decide about fiscal receipts, and the settings.
class FiscalRepository(final Pool<void> _database) {
  /// How many finished receipts to show.
  static const _finishedCount = 20;

  /// Every receipt that is not finished, and the latest that are.
  Future<FiscalReceiptsDto> receipts() async {
    final settings = await _database.execute(
      'SELECT is_on FROM fiscal_settings',
    );
    final rows = await _database.execute(
      Sql.named('''
WITH shown AS (
  (SELECT * FROM fiscal_receipts WHERE status NOT IN ('issued', 'byHand'))
  UNION ALL
  (SELECT * FROM fiscal_receipts WHERE status IN ('issued', 'byHand')
   ORDER BY finished_at DESC LIMIT @count)
)
SELECT r.bill_id::text, (extract(epoch FROM r.next_attempt_at) * 1000000)::int8,
  r.status, r.problem, r.problem_detail, b.closed_at,
  b.currency_code,
  (SELECT sum(amount_minor_units)::int8 FROM payment_events p
   WHERE p.bill_id = b.id AND p.kind <> 'refund'),
  (SELECT concat_ws(' ', table_zone::text, table_name::text) FROM orders o
   WHERE o.bill_id = b.id ORDER BY number DESC LIMIT 1),
  b.is_takeaway
FROM shown r JOIN bills b ON b.id = r.bill_id
ORDER BY r.finished_at DESC NULLS FIRST, r.status <> 'stopped', b.closed_at'''),
      parameters: {'count': _finishedCount},
    );
    return FiscalReceiptsDto(
      isOn: settings.single.single! as bool,
      receipts: [
        for (final row in rows)
          FiscalReceiptDto(
            billId: row[0]! as String,
            version: row[1]! as int,
            status: .fromName(row[2]! as String),
            problem: switch (row[3]) {
              final String name => FiscalProblem.fromName(name),
              _ => null,
            },
            detail: row[4] as String?,
            closedAt: row[5]! as DateTime,
            total: Money(
              currencyCode: row[6]! as String,
              minorUnits: row[7]! as int,
            ),
            tableName: row[8]! as String,
            isTakeaway: row[9]! as bool,
          ),
      ],
      corrections: await _corrections(),
    );
  }

  Future<List<FiscalCorrectionDto>> _corrections() async => [
    for (final row in await _database.execute('''
SELECT c.id, c.kind, c.bill_id::text, c.amount_minor_units, b.currency_code,
  c.created_at, coalesce(c.office_code, r.office_code),
  coalesce(
    (SELECT concat_ws(' ', table_zone::text, table_name::text) FROM orders o
     WHERE o.bill_id = b.id ORDER BY number DESC LIMIT 1),
    -- All orders have moved to other bills since.
    (SELECT concat_ws(' ', zone::text, name::text) FROM venue_tables t
     WHERE t.id = b.table_id),
    '?'
  ), b.is_takeaway
FROM fiscal_corrections c JOIN bills b ON b.id = c.bill_id
  -- After an undo, the bill's receipt is another one.
  LEFT JOIN fiscal_receipts r ON r.bill_id = c.bill_id AND c.kind = 'refund'
WHERE c.done_at IS NULL ORDER BY c.id'''))
      FiscalCorrectionDto(
        id: row[0]! as int,
        kind: .fromName(row[1]! as String),
        billId: row[2]! as String,
        amount: Money(
          minorUnits: row[3]! as int,
          currencyCode: row[4]! as String,
        ),
        createdAt: row[5]! as DateTime,
        officeCode: row[6] as String?,
        tableName: row[7]! as String,
        isTakeaway: row[8]! as bool,
      ),
  ];

  /// Notes that [accountId] has made the correction [id] in the till. Does
  /// nothing if somebody has already.
  Future<ApiResult<void>> finishCorrection(
    int id, {
    required String accountId,
  }) async {
    final rows = await _database.execute(
      Sql.named('''
UPDATE fiscal_corrections SET
  done_by = CASE WHEN done_at IS NULL THEN @account:uuid ELSE done_by END,
  done_at = coalesce(done_at, now())
WHERE id = @id:int8 RETURNING 1'''),
      parameters: {'id': id, 'account': accountId},
    );
    return rows.isEmpty ? Err(_noCorrection) : const Ok(null);
  }

  /// Has a receipt sent again, or sooner, for the staff member [accountId].
  Future<ApiResult<void>> retry(
    RetryFiscalReceiptRequest request, {
    required String accountId,
  }) => _decide(request.billId, accountId, (status, problem, version) {
    if (status == .stopped) {
      if (version != request.version) {
        return Err(_changed);
      }
      return problem == .unclear && !request.isNotInTill
          ? Err(_mayBeInTill)
          // Only sales that the till does not have get to this status.
          : const Ok(
              "status = 'queued', problem = NULL, problem_detail = NULL, "
              'attempts = 0',
            );
    }
    return status == .queued || status == .created
        ? const Ok('attempts = 0')
        : Err(_changed);
  });

  /// Stops sending a receipt, because the staff member [accountId] takes care
  /// of it in the till.
  Future<ApiResult<void>> finishByHand(
    FiscalReceiptByHandRequest request, {
    required String accountId,
  }) => _decide(
    request.billId,
    accountId,
    (status, _, version) => switch (status) {
      .stopped ||
      .queued ||
      .created when version == request.version => const Ok(
        "status = 'byHand', problem = NULL, problem_detail = NULL, "
        'finished_at = now()',
      ),
      _ => Err(_changed),
    },
  );

  /// Makes the changes that [decide] wants for a receipt with this status. Any
  /// worker that still has the receipt loses it.
  Future<ApiResult<void>> _decide(
    String billId,
    String accountId,
    ApiResult<String> Function(
      FiscalStatus status,
      FiscalProblem? problem,
      int version,
    )
    decide,
  ) async {
    if (!isUuid(billId)) {
      return Err(_notFound);
    }
    return await _database.runTx((tx) async {
      final rows = await tx.execute(
        Sql.named('''
SELECT status, problem, (extract(epoch FROM next_attempt_at) * 1000000)::int8
FROM fiscal_receipts
WHERE bill_id = @bill:uuid FOR UPDATE'''),
        parameters: {'bill': billId},
      );
      if (rows.isEmpty) {
        return Err(_notFound);
      }
      final [status, problem, version] = rows.single;
      final decision = decide(
        .fromName(status! as String),
        problem == null ? null : .fromName(problem as String),
        version! as int,
      );
      if (decision.valueOrNull case final changes?) {
        await tx.execute(
          Sql.named('''
UPDATE fiscal_receipts
SET $changes, account_id = @account:uuid, next_attempt_at = clock_timestamp()
WHERE bill_id = @bill:uuid'''),
          parameters: {'bill': billId, 'account': accountId},
        );
      }
      return decision.map((_) {});
    });
  }

  /// How the till is set up.
  Future<FiscalSettingsDto> settings() => _settings(_database);

  Future<FiscalSettingsDto> _settings(Session session, [String? lock]) async {
    final rows = await session.execute(
      'SELECT is_on, cash_method_id, card_method_id, online_method_id '
      'FROM fiscal_settings '
      '${lock ?? ''}',
    );
    final articles = await session.execute(
      'SELECT item_id::text, article_id FROM fiscal_articles',
    );
    final [isOn, cash, card, online] = rows.single;
    return FiscalSettingsDto(
      isOn: isOn! as bool,
      cashMethodId: cash as String?,
      cardMethodId: card as String?,
      onlineMethodId: online as String?,
      articleIds: {
        for (final row in articles) row[0]! as String: row[1]! as String,
      },
    );
  }

  /// Replaces the settings. Articles of items that are not on the menu now stay
  /// as they were. Receipts that waited for settings are sent. Fails if there
  /// are other settings than [before] by now, but not if these are the new ones,
  /// because then only the answer to an earlier try got lost. The activity log
  /// says that the account [by] did it.
  Future<ApiResult<void>> save(
    FiscalSettingsDto settings, {
    required FiscalSettingsDto before,
    required String by,
  }) => _database.runTx((tx) async {
    final current = await _settings(tx, 'FOR UPDATE');
    if (current != before && current != settings) {
      return Err(_otherSettings);
    }
    await tx.execute(
      Sql.named('''
UPDATE fiscal_settings
SET is_on = @isOn, cash_method_id = @cash, card_method_id = @card,
  online_method_id = @online'''),
      parameters: {
        'isOn': settings.isOn,
        'cash': settings.cashMethodId,
        'card': settings.cardMethodId,
        'online': settings.onlineMethodId,
      },
    );
    await tx.execute(
      'DELETE FROM fiscal_articles WHERE item_id IN (SELECT id FROM menu_items)',
    );
    await tx.execute(
      Sql.named('''
INSERT INTO fiscal_articles (item_id, article_id)
SELECT m.id, a.article
FROM unnest(@items:_text, @articles:_text) a(item, article)
JOIN menu_items m ON m.id = a.item'''),
      parameters: {
        'items': [...settings.articleIds.keys],
        'articles': [...settings.articleIds.values],
      },
    );
    // The till has never heard of these. A worker that is at one of them now has
    // the old settings, and loses it.
    await tx.execute('''
UPDATE fiscal_receipts
SET status = 'queued', problem = NULL, problem_detail = NULL, attempts = 0,
  next_attempt_at = clock_timestamp()
WHERE status = 'queued'
  OR (
    status = 'stopped'
    AND problem IN ('articles', 'credentials', 'mixedPayment')
  )''');
    if (await _settings(tx) != current) {
      await noteChange(tx, .tillChanged, ActivityChangeDto(), by: by);
    }
    return const Ok(null);
  });
}

final _notFound = ApiError(code: .notFound, message: 'No such receipt.');
final _noCorrection = ApiError(code: .notFound, message: 'No such correction.');
final _changed = ApiError(
  code: .conflict,
  message: 'This receipt is finished, or on its way to the till.',
  fieldErrors: const {'status': 'changed'},
);
final _otherSettings = ApiError(
  code: .conflict,
  message: 'Another admin has changed the settings.',
  fieldErrors: const {'settings': 'changed'},
);
final _mayBeInTill = ApiError(
  code: .conflict,
  message: 'The till may have this sale. Look there first.',
  fieldErrors: const {'isNotInTill': 'required'},
);
