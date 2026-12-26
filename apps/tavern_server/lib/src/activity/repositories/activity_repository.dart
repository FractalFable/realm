import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';

/// Reads what staff did from the tables that remember it, in Postgres. Only what
/// no other table remembers has one of its own, `staff_changes`. What
/// the others forget is gone here too: the changes of something that is no longer in
/// stock, and who made a receipt by hand once its payment is undone.
class ActivityRepository(final Pool<void> _database) {
  /// How many entries one answer has at most.
  static const pageSize = 50;

  /// The newest entries that [request] asks for, or those after its `after`.
  Future<ApiResult<ActivityLogDto>> read(ActivityLogRequest request) async {
    final ActivityLogRequest(:group, :accountId, :after) = request;
    final cursor = after == null ? null : _Cursor.parse(after);
    if (after != null && cursor == null) {
      return Err(_wrongCursor);
    }
    return await _database.runTx(
      // All of it as it was at one moment.
      settings: TransactionSettings(
        isolationLevel: .repeatableRead,
        accessMode: .readOnly,
      ),
      (tx) async {
        final found = <_Entry>[
          if (accountId == null || isUuid(accountId))
            for (final source in _Source.values)
              if (group == null || source.group == group)
                for (final row in await tx.execute(
                  Sql.named('''
SELECT e.at, e.id, coalesce(p.display_name::text, a.email), e.details
FROM (${source.sql}) e
LEFT JOIN accounts a ON a.id = e.account_id
LEFT JOIN staff_profiles p ON p.account_id = a.id'''),
                  parameters: {
                    'account': accountId,
                    'at': cursor?.at,
                    'id': cursor?.id,
                  },
                ))
                  _entry(source, row),
        ]..sort((a, b) => b.cursor.compareTo(a.cursor));
        final page = found.take(pageSize).toList();
        return Ok(
          ActivityLogDto(
            entries: [for (final entry in page) entry.activity],
            next: found.length > pageSize ? '${page.last.cursor}' : null,
            people: [
              for (final row in await tx.execute('''
SELECT id::text, coalesce(display_name::text, email)
FROM accounts LEFT JOIN staff_profiles ON account_id = id
ORDER BY coalesce(display_name::text, email) COLLATE "und-x-icu", id'''))
                ActivityPersonDto(
                  accountId: row[0]! as String,
                  name: row[1]! as String,
                ),
            ],
          ),
        );
      },
    );
  }

  static _Entry _entry(_Source source, ResultRow row) {
    final [at as DateTime, id as String, by as String?, details] = row;
    return (
      cursor: _Cursor(at, id),
      activity: ActivityDto.fromJson({
        'kind': source.name,
        ...details! as Map<String, Object?>,
        'id': id,
        'at': at.toUtc().toIso8601String(),
        'by': by,
      }),
    );
  }
}

typedef _Entry = ({_Cursor cursor, ActivityDto activity});

/// The place of an entry in the log. The id decides between two of one moment.
class const _Cursor(final DateTime at, final String id)
    implements Comparable<_Cursor> {
  static final _pattern = RegExp(
    r'^(\d{1,16})\.([a-zA-Z]{1,20}:[0-9a-f:-]{1,60})$',
  );

  static _Cursor? parse(String text) => switch (_pattern.firstMatch(text)) {
    null => null,
    final match => _Cursor(
      .fromMicrosecondsSinceEpoch(int.parse(match[1]!), isUtc: true),
      match[2]!,
    ),
  };

  @override
  int compareTo(_Cursor other) => switch (at.compareTo(other.at)) {
    0 => id.compareTo(other.id),
    final order => order,
  };

  @override
  String toString() => '${at.microsecondsSinceEpoch}.$id';
}

/// Picks and sorts the rows of one source, which has [at], [id] and
/// `account_id`. The names are fixed here and never come from a request.
String _page(String at, String id, [String account = 'account_id']) =>
    '''
(@account:uuid IS NULL OR $account = @account:uuid)
  AND (@at:timestamptz IS NULL
    OR ($at, ($id) COLLATE "C") < (@at:timestamptz, @id:text))
ORDER BY $at DESC, ($id) COLLATE "C" DESC
LIMIT ${ActivityRepository.pageSize + 1}''';

/// The table of the bill `b`, as its newest order calls it.
const _tableOfBill = '''
(SELECT jsonb_build_object('name', o.table_name, 'zone', o.table_zone,
    'isTakeaway', b.is_takeaway)
  FROM orders o WHERE o.bill_id = b.id ORDER BY o.number DESC LIMIT 1)''';

/// The table of the order `o` on the bill `b`.
const _tableOfOrder = '''
jsonb_build_object('name', o.table_name, 'zone', o.table_zone,
  'isTakeaway', b.is_takeaway)''';

String _money(String units) =>
    "jsonb_build_object('minorUnits', $units, 'currencyCode', b.currency_code)";

/// A table that remembers what staff did. Each has the name of its kind, or of
/// one of them if its rows say which one they are.
enum _Source(final ActivityGroup group) {
  discount(.discounts),
  itemRemoved(.removals),
  orderCancelled(.removals),
  refund(.money),
  excessReturned(.money),
  receiptByHand(.money),
  receiptCorrected(.money),
  stockCounted(.stock),
  keySaved(.keys),
  menuChange(.menu),
  settingsChange(.settings),
  staffChange(.staff);

  /// Selects `at`, `id`, `account_id`, and `details` as [ActivityDto] has them.
  String get sql => switch (this) {
    // One discount has a row for each line, all from one transaction.
    discount =>
      '''
SELECT d.at, d.id, d.account_id, jsonb_build_object(
  'table', $_tableOfOrder,
  'amount', ${_money('d.amount')},
  'percentOff', d.percent_off,
  'quantity', d.quantity,
  'item', CASE WHEN d.lines = 1 THEN coalesce(
    (SELECT name::jsonb FROM order_lines l
     WHERE l.order_id = d.order_id AND l.position = d.position),
    (SELECT name::jsonb FROM order_removals r
     WHERE r.order_id = d.order_id AND r.position = d.position LIMIT 1)
  ) END) AS details
FROM (
  SELECT * FROM (
    SELECT given_at AS at, 'discount:' || min(id) AS id, account_id, percent_off,
      count(*) AS lines, sum(quantity)::int4 AS quantity,
      sum(quantity * (new_price_minor_units - old_price_minor_units))::int8
        AS amount,
      (array_agg(order_id ORDER BY id))[1] AS order_id,
      (array_agg(position ORDER BY id))[1] AS position
    FROM order_discounts GROUP BY given_at, account_id, percent_off
  ) given
  WHERE ${_page('at', 'id')}
) d
JOIN orders o ON o.id = d.order_id JOIN bills b ON b.id = o.bill_id''',
    itemRemoved =>
      '''
SELECT r.removed_at AS at, r.key AS id, r.account_id, jsonb_build_object(
  'table', $_tableOfOrder,
  'orderNumber', o.number,
  'amount', ${_money('-r.quantity * r.unit_price_minor_units')},
  'quantity', r.quantity,
  'item', r.name::jsonb) AS details
FROM (
  SELECT * FROM (
    SELECT *, 'itemRemoved:' || order_id || ':' || position || ':' || seen AS key
    FROM order_removals
  ) removed
  WHERE ${_page('removed_at', 'key')}
) r
JOIN orders o ON o.id = r.order_id JOIN bills b ON b.id = o.bill_id''',
    // Removing the last item cancels the order too, which is one thing to do.
    // After a refund, that already says what the guest got back.
    orderCancelled =>
      '''
SELECT c.changed_at AS at, c.key AS id, c.account_id, jsonb_build_object(
  'table', $_tableOfOrder,
  'orderNumber', o.number,
  'amount', CASE WHEN NOT EXISTS (
    SELECT FROM payment_events p WHERE p.bill_id = b.id AND p.kind = 'refund'
      AND p.recorded_at <= c.changed_at
  ) THEN ${_money('''
(SELECT -coalesce(sum(quantity * unit_price_minor_units), 0)::int8
    FROM order_lines WHERE order_id = o.id)''')} END) AS details
FROM (
  SELECT * FROM (
    SELECT *, 'orderCancelled:' || id AS key FROM order_status_changes s
    WHERE status = 'cancelled' AND NOT EXISTS (
      SELECT FROM order_removals r
      WHERE r.order_id = s.order_id AND r.removed_at = s.changed_at
    )
  ) cancelled
  WHERE ${_page('changed_at', 'key')}
) c
JOIN orders o ON o.id = c.order_id JOIN bills b ON b.id = o.bill_id''',
    refund =>
      '''
SELECT m.recorded_at AS at, m.key_ AS id, m.account_id, jsonb_build_object(
  'kind', CASE m.kind WHEN 'undo' THEN 'paymentUndone' ELSE 'refund' END,
  'table', $_tableOfBill,
  'amount', ${_money('m.amount_minor_units')},
  'method', m.method,
  'reason', m.reason) AS details
FROM (
  SELECT * FROM (
    SELECT *, 'refund:' || id AS key_ FROM payment_events
    WHERE kind IN ('undo', 'refund')
  ) back
  WHERE ${_page('recorded_at', 'key_')}
) m
JOIN bills b ON b.id = m.bill_id''',
    excessReturned =>
      '''
SELECT m.returned_at AS at, m.key AS id, m.returned_by AS account_id,
  jsonb_build_object(
    'table', jsonb_build_object('name', m.table_name, 'zone', m.table_zone,
      'isTakeaway', b.is_takeaway),
    'amount', ${_money('-m.excess_minor_units')}) AS details
FROM (
  SELECT * FROM (
    SELECT *, 'excessReturned:' || id AS key FROM online_payments
    WHERE returned_at IS NOT NULL
  ) back
  WHERE ${_page('returned_at', 'key', 'returned_by')}
) m
JOIN bills b ON b.id = m.bill_id''',
    receiptByHand =>
      '''
SELECT f.finished_at AS at, f.key AS id, f.account_id, jsonb_build_object(
  'table', $_tableOfBill,
  'amount', ${_money('''
(SELECT sum(amount_minor_units)::int8 FROM payment_events p
    WHERE p.bill_id = b.id AND p.kind <> 'refund')''')}) AS details
FROM (
  SELECT * FROM (
    SELECT *, 'receiptByHand:' || bill_id AS key FROM fiscal_receipts
    WHERE status = 'byHand'
  ) receipts
  WHERE ${_page('finished_at', 'key')}
) f
JOIN bills b ON b.id = f.bill_id''',
    receiptCorrected =>
      '''
SELECT f.done_at AS at, f.key AS id, f.done_by AS account_id, jsonb_build_object(
  'table', $_tableOfBill,
  'amount', ${_money('f.amount_minor_units')}) AS details
FROM (
  SELECT * FROM (
    SELECT *, 'receiptCorrected:' || id AS key FROM fiscal_corrections
    WHERE done_at IS NOT NULL
  ) corrections
  WHERE ${_page('done_at', 'key', 'done_by')}
) f
JOIN bills b ON b.id = f.bill_id''',
    stockCounted =>
      '''
SELECT c.changed_at AS at, c.key AS id, c.account_id, jsonb_build_object(
  'kind', CASE c.kind WHEN 'counted' THEN 'stockCounted'
    WHEN 'received' THEN 'stockReceived' ELSE 'stockOpened' END,
  'stockName', s.name,
  'inStock', c.in_stock,
  'openMl', c.open_ml,
  'isPoured', s.container_ml IS NOT NULL) AS details
FROM (
  SELECT * FROM (
    SELECT *, 'stockCounted:' || id AS key FROM stock_changes
    WHERE kind IN ('counted', 'received', 'opened')
  ) changes
  WHERE ${_page('changed_at', 'key')}
) c
JOIN stock_items s ON s.id = c.stock_id''',
    keySaved =>
      '''
SELECT changed_at AS at, key AS id, account_id, jsonb_build_object(
  'kind', CASE change WHEN 'saved' THEN 'keySaved' ELSE 'keyDeleted' END,
  'provider', provider) AS details
FROM (
  SELECT *, 'keySaved:' || id AS key FROM integration_credential_changes
) changes
WHERE ${_page('changed_at', 'key')}''',
    menuChange || settingsChange || staffChange =>
      '''
SELECT changed_at AS at, key AS id, account_id,
  jsonb_build_object('kind', kind, 'change', details) AS details
FROM (
  SELECT *, '$name:' || id AS key FROM staff_changes
  WHERE kind IN (${_kindsOf(group)})
) changes
WHERE ${_page('changed_at', 'key')}''',
  };

  /// Leaves out what only a newer server knows.
  static String _kindsOf(ActivityGroup group) => [
    for (final kind in ActivityKind.values)
      if (kind.group == group) "'${kind.name}'",
  ].join(', ');
}

final _wrongCursor = ApiError(
  code: .validationFailed,
  message: 'This does not say where to go on.',
  fieldErrors: const {'after': 'invalid'},
);
