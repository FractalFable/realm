import 'dart:convert';
import 'dart:typed_data';

import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../bills/repositories/bill_ledger.dart';
import '../../db/uuid.dart';
import '../../menu/repositories/category_hours.dart';
import '../../menu/repositories/option_groups.dart';
import '../../push/repositories/order_notice_repository.dart';
import '../../stock/repositories/stock_ledger.dart';
import '../../venue_code/repositories/venue_code_repository.dart';

/// An item as it is on the menu now, with how many of it a guest wants.
typedef OrderedItem = ({
  String id,
  LocalizedText name,

  /// Of one piece, with what the options add.
  Money price,

  /// What [price] would be outside happy hours, or `null` if it is the same.
  Money? fullPrice,
  List<MenuOptionDto> options,
  bool isAvailable,

  /// Whether it is within the hours of its category.
  bool isServedNow,
  int quantity,
  PrepStation station,
});

/// Where an order goes.
sealed class const OrderPlace();

/// To the table whose QR code a guest has scanned.
final class const ScannedTable(final TableCode code) extends OrderPlace;

/// To the table that staff have chosen.
final class const ChosenTable(final String id) extends OrderPlace;

/// To whoever collects it.
final class const Pickup(final String name) extends OrderPlace;

/// Stores orders and the bills they belong to in Postgres.
class OrderRepository(final Pool<void> _database) {
  /// How many takeaway orders can wait for staff to look at them. Anybody on
  /// the internet can send one, and more than this is no good for a kitchen.
  static const maxWaitingTakeaway = 20;

  /// Stores an order, unless there is one with this token already: then that
  /// one is the answer, and not new.
  ///
  /// [check] sees the items as the menu has them now, without those that are
  /// gone or that guests cannot have with these options, and says what is wrong.
  /// Without [hasOptions], items have no choices and extras. The [happyHours]
  /// that are on make some of them cheaper. [localTime] is what the venue's clock
  /// shows, and with `null` everything is served.
  ///
  /// [checkVenueCode] sees the venue's code, if there is one yet, and says
  /// whether the guest may order with theirs. It is not asked about an order
  /// that is there already, or if `null`.
  ///
  /// If there is a [refusal], it is the answer to every order that is new.
  ///
  /// [takenBy] is the account of the staff member who took the order, or `null`
  /// if a guest placed it.
  Future<ApiResult<({OrderDto order, bool isNew})>> place(
    List<OrderItemRequest> wanted, {
    required OrderPlace place,
    required String? takenBy,
    required Uint8List tokenHash,
    required String? note,
    required bool hasOptions,
    required List<HappyHourDto> happyHours,
    required DateTime? localTime,
    required ApiError? Function(VenueCode? now)? checkVenueCode,
    required ApiError? refusal,
    required ApiError? Function(List<OrderedItem> items) check,
  }) => _database.runTx((tx) async {
    // The same order sent twice at once waits here, whatever its table is.
    await tx.execute(
      Sql.named('SELECT pg_advisory_xact_lock(@key:int8)'),
      parameters: {'key': ByteData.sublistView(tokenHash).getInt64(0)},
    );
    // One order at a time for each table, so that it gets one open bill.
    final tables = switch (place) {
      ScannedTable(:final code) => await _lockTable(
        tx,
        'code = @key',
        code.value,
      ),
      ChosenTable(:final id) when isUuid(id) => await _lockTable(
        tx,
        'id = @key:uuid',
        id,
      ),
      ChosenTable() => const <ResultRow>[],
      Pickup() => null,
    };
    // Also if the code has changed since the first try.
    final known = await _read(tx, 'token_hash = @hash:bytea', {
      'hash': tokenHash,
    });
    if (known.isNotEmpty) {
      return Ok((order: known.single, isNew: false));
    }
    if (refusal != null) {
      return Err(refusal);
    }
    // That is against strangers who order for fun, and staff see who orders.
    if (tables == null && takenBy == null && !await _hasRoomForTakeaway(tx)) {
      return Err(_tooManyWaiting);
    }
    if (tables != null && tables.isEmpty) {
      return Err(place is ChosenTable ? _tableGone : _noTable);
    }
    if (checkVenueCode != null) {
      final now = await VenueCodeRepository.read(tx);
      if (checkVenueCode(now?.code) case final error?) {
        return Err(error);
      }
    }
    final (tableId, name, zone) = switch (place) {
      Pickup(:final name) => (null, name, null),
      _ => (
        tables!.single[0]! as String,
        tables.single[1]! as String,
        tables.single[2] as String?,
      ),
    };

    final items = await _items(
      tx,
      wanted,
      hasOptions: hasOptions,
      happyHours: happyHours,
      localTime: localTime,
    );
    if (check(items) case final error?) {
      return Err(error);
    }
    final currency = items.first.price.currencyCode;
    final billId = tableId == null
        ? await openTakeawayBill(tx, currency: currency)
        : await openBillOf(tx, tableId, currency: currency);
    if (billId == null) {
      return Err(_otherCurrency);
    }

    final rows = await tx.execute(
      Sql.named('''
INSERT INTO orders
  (bill_id, table_name, table_zone, token_hash, note, taken_by)
VALUES (@bill:uuid, @name:text, @zone:text, @hash:bytea, @note:text,
  @takenBy:uuid)
RETURNING id::text'''),
      parameters: {
        'bill': billId,
        'name': name,
        'zone': zone,
        'hash': tokenHash,
        'note': note,
        'takenBy': takenBy,
      },
    );
    final orderId = rows.single.first! as String;
    await tx.execute(
      Sql.named(
        '''
INSERT INTO order_lines
  (order_id, position, item_id, name, quantity, unit_price_minor_units, station,
  options, full_price_minor_units)
SELECT @order:uuid, position - 1, item_id, name::jsonb, quantity, price, station,
  options::jsonb, full_price
FROM unnest(@ids:_text, @names:_text, @quantities:_int4, @prices:_int8,
    @stations:_text, @options:_text, @fullPrices:_int8)
  WITH ORDINALITY AS lines
    (item_id, name, quantity, price, station, options, full_price, position)''',
      ),
      parameters: {
        'order': orderId,
        'ids': [for (final item in items) item.id],
        'names': [for (final item in items) jsonEncode(item.name.toJson())],
        'quantities': [for (final item in items) item.quantity],
        'prices': [for (final item in items) item.price.minorUnits],
        'fullPrices': [for (final item in items) item.fullPrice?.minorUnits],
        'stations': [for (final item in items) item.station.name],
        'options': [
          for (final item in items)
            jsonEncode([
              for (final option in item.options)
                {
                  'id': option.id,
                  'name': option.name.toJson(),
                  'priceMinorUnits': option.price.minorUnits,
                },
            ]),
        ],
      },
    );
    await takeStock(tx, orderId); // Last, because of the order of locks.
    final placed = await _read(tx, 'id = @id:uuid', {'id': orderId});
    return Ok((order: placed.single, isNew: true));
  });

  static Future<List<ResultRow>> _lockTable(
    TxSession tx,
    String where,
    String key,
  ) => tx.execute(
    Sql.named('''
SELECT id::text, name::text, zone::text FROM venue_tables
WHERE $where FOR NO KEY UPDATE'''),
    parameters: {'key': key},
  );

  static Future<bool> _hasRoomForTakeaway(TxSession tx) async {
    // One at a time, or many at once would all find room.
    await tx.execute('SELECT pg_advisory_xact_lock(7236002)');
    final rows = await tx.execute('''
SELECT count(*)::int4 FROM orders o JOIN bills b ON b.id = o.bill_id
WHERE b.is_takeaway AND o.status = 'placed' AND o.taken_by IS NULL
  AND o.status NOT IN ('served', 'cancelled') -- For the index.''');
    return rows.single.single! as int < maxWaitingTakeaway;
  }

  /// The items of [wanted] that are on the menu and can have these options, in
  /// the same order.
  static Future<List<OrderedItem>> _items(
    TxSession tx,
    List<OrderItemRequest> wanted, {
    required bool hasOptions,
    required List<HappyHourDto> happyHours,
    required DateTime? localTime,
  }) async {
    final rows = await tx.execute(
      Sql.named('''
SELECT i.id::text, i.name, i.price_minor_units, i.currency_code,
  i.is_available, c.station, c.id::text
FROM menu_items i JOIN menu_categories c ON c.id = i.category_id
WHERE i.id = ANY(@ids:_text)'''),
      parameters: {
        // Postgres cannot even look for a NUL character.
        'ids': [
          for (final item in wanted)
            if (!item.itemId.contains('\u0000')) item.itemId,
        ],
      },
    );
    final byId = {for (final row in rows) row.first! as String: row};
    final groups = {
      if (hasOptions)
        for (final group in await readOptionGroups(tx)) group.id: group,
    };
    final groupIds = hasOptions
        ? await readItemGroups(tx)
        : const <String, List<String>>{};
    final hours = localTime == null
        ? const <String, List<WeeklyHoursDto>>{}
        : await readCategoryHours(tx);
    List<MenuOptionDto>? pick(String itemId, Set<String> optionIds) =>
        pickOptions([
          for (final id in groupIds[itemId] ?? const <String>[]) ?groups[id],
        ], optionIds);
    Money regular(ResultRow row) =>
        Money(minorUnits: row[2]! as int, currencyCode: row[3]! as String);
    Money? reduced(ResultRow row) =>
        happyHours.priceNow(row[6]! as String, regular(row));
    Money withOptions(Money price, List<MenuOptionDto> options) =>
        options.fold(price, (sum, option) => sum + option.price);
    return [
      for (final OrderItemRequest(:itemId, :quantity, :optionIds) in wanted)
        if ((byId[itemId], pick(itemId, optionIds)) case (
          final row?,
          final options?,
        ))
          (
            id: itemId,
            name: _text(row[1]),
            price: withOptions(reduced(row) ?? regular(row), options),
            fullPrice: reduced(row) == null
                ? null
                : withOptions(regular(row), options),
            options: options,
            isAvailable: row[4]! as bool,
            isServedNow:
                localTime == null ||
                (hours[row[6]] ?? const []).areOnAt(localTime),
            quantity: quantity,
            station: .fromName(row[5]! as String),
          ),
    ];
  }

  /// The orders with these token hashes, oldest first.
  Future<OrderListDto> withTokens(List<List<int>> hashes) async => OrderListDto(
    await _read(_database, 'token_hash = ANY(@hashes:_bytea)', {
      'hashes': hashes,
    }),
  );

  /// Every order that is neither served nor cancelled, oldest first.
  Future<OrderListDto> open() async => OrderListDto(
    await _read(_database, "status NOT IN ('served', 'cancelled')", const {}),
  );

  /// Moves an order on, and remembers that [accountId] did it.
  Future<ApiResult<void>> setStatus(
    String id,
    OrderStatus status, {
    required String accountId,
  }) async {
    if (!isUuid(id)) {
      return Err(_notFound);
    }
    return await _database.runTx((tx) async {
      await lockAllBills(tx);
      final rows = await tx.execute(
        Sql.named('''
SELECT status, bill_id::text FROM orders WHERE id = @id:uuid FOR UPDATE'''),
        parameters: {'id': id},
      );
      if (rows.isEmpty) {
        return Err(_notFound);
      }
      final now = OrderStatus.fromName(rows.single.first! as String);
      if (!now.canBecome(status)) {
        return Err(_tooLate);
      }
      final billId = rows.single[1]! as String;
      final bill = await lockBill(tx, billId);
      if (status == .cancelled) {
        final (:total, :paid, isWaiting: _) = await balanceOf(tx, billId);
        // Once guests have their money back, there is no reason to make it.
        final back = bill!.isOpen ? 0 : await refundedOf(tx, billId);
        if (total - await priceOf(tx, id) < paid - back) {
          return Err(_paid);
        }
      }
      await saveStatus(tx, id, status, accountId: accountId);
      if (status.isFinal) {
        await closeIfSettled(tx, billId);
      }
      return const Ok(null);
    });
  }

  /// Stores the new [status] of a locked order, and that [accountId] chose it.
  static Future<void> saveStatus(
    TxSession tx,
    String id,
    OrderStatus status, {
    required String accountId,
  }) async {
    await tx.execute(
      Sql.named('UPDATE orders SET status = @status WHERE id = @id:uuid'),
      parameters: {'id': id, 'status': status.name},
    );
    await tx.execute(
      Sql.named('''
INSERT INTO order_status_changes (order_id, status, account_id)
VALUES (@id:uuid, @status, @account:uuid)'''),
      parameters: {'id': id, 'status': status.name, 'account': accountId},
    );
    await OrderNoticeRepository.note(tx, id, status);
    if (status == .cancelled) {
      await returnStock(tx, id, accountId: accountId);
    }
  }

  static Future<List<OrderDto>> _read(
    Session session,
    String where,
    Map<String, Object?> parameters,
  ) async => [
    for (final (billId: _, :order) in await read(session, where, parameters))
      order,
  ];

  /// What staff have taken off the order `o`, or `NULL`. If they took off all
  /// that was left, its last line stays, and the order is cancelled instead.
  static const _removed = '''
(SELECT jsonb_agg(jsonb_build_object('name', name, 'quantity', quantity,
    'price', price, 'options', options) ORDER BY position)
  FROM (
    SELECT r.position, (array_agg(r.name))[1] AS name,
      sum(r.quantity) AS quantity, min(r.unit_price_minor_units) AS price,
      (array_agg(r.options))[1] AS options
    FROM order_removals r
    WHERE r.order_id = o.id AND NOT EXISTS (
      SELECT FROM order_lines l WHERE l.order_id = r.order_id
        AND l.position = r.position AND l.quantity >= r.seen
    )
    GROUP BY r.position
  ) removed)''';

  /// Reads the orders that match [where], oldest first, each with the id of its
  /// bill.
  static Future<List<({String billId, OrderDto order})>> read(
    Session session,
    String where,
    Map<String, Object?> parameters,
  ) async {
    // One statement, so an order never comes without its lines.
    final rows = await session.execute(
      Sql.named('''
SELECT o.id::text, o.number, o.status, o.note::text, o.placed_at,
  o.table_name::text, o.table_zone::text, b.currency_code,
  l.name, l.quantity, l.unit_price_minor_units, b.id::text, l.options,
  b.is_takeaway, coalesce(p.display_name::text, a.email), l.position,
  $_removed, l.full_price_minor_units, l.percent_off,
  l.ordered_price_minor_units
FROM (SELECT * FROM orders WHERE $where) o
JOIN bills b ON b.id = o.bill_id
LEFT JOIN accounts a ON a.id = o.taken_by
LEFT JOIN staff_profiles p ON p.account_id = a.id
JOIN order_lines l ON l.order_id = o.id
ORDER BY o.number, l.position'''),
      parameters: parameters,
    );
    final byId = <String, List<ResultRow>>{};
    for (final row in rows) {
      (byId[row.first! as String] ??= []).add(row);
    }
    return [
      for (final rows in byId.values)
        (billId: rows.first[11]! as String, order: _order(rows)),
    ];
  }

  static OrderDto _order(List<ResultRow> rows) {
    final first = rows.first;
    Money money(int minorUnits) =>
        Money(minorUnits: minorUnits, currencyCode: first[7]! as String);
    final lines = [
      for (final row in rows)
        OrderLineDto(
          name: _text(row[8]),
          quantity: row[9]! as int,
          unitPrice: money(row[10]! as int),
          options: optionNames(row[12]),
          fullPrice: switch (row[17]) {
            final int price => money(price),
            _ => null,
          },
          percentOff: row[18] as int?,
          orderedPrice: switch (row[19]) {
            final int price => money(price),
            _ => null,
          },
          position: row[15]! as int,
        ),
    ];
    return OrderDto(
      id: first[0]! as String,
      number: first[1]! as int,
      status: .fromName(first[2]! as String),
      note: first[3] as String?,
      placedAt: first[4]! as DateTime,
      table: GuestTableDto(
        name: first[5]! as String,
        zone: first[6] as String?,
        isTakeaway: first[13]! as bool,
      ),
      takenBy: first[14] as String?,
      removed: [
        for (final json in first[16] as List<Object?>? ?? const [])
          if (json case {
            'name': final Object name,
            'quantity': final int quantity,
            'price': final int price,
            'options': final Object options,
          })
            OrderLineDto(
              name: _text(name),
              quantity: quantity,
              unitPrice: money(price),
              options: optionNames(options),
            ),
      ],
      lines: lines,
      total: money(
        lines.fold(
          0,
          (sum, line) => sum + line.quantity * line.unitPrice.minorUnits,
        ),
      ),
    );
  }
}

/// The names of the options that a line of an order has in the database.
List<LocalizedText> optionNames(Object? json) => [
  for (final option in json! as List<Object?>)
    _text((option! as Map<String, Object?>)['name']),
];

LocalizedText _text(Object? json) =>
    LocalizedText.fromJson(json! as Map<String, Object?>);

final _noTable = ApiError(
  code: .notFound,
  message: 'This code does not belong to a table any more.',
);
final _tableGone = ApiError(
  code: .notFound,
  message: 'There is no such table any more.',
);
final _tooManyWaiting = ApiError(
  code: .conflict,
  message: 'Too many takeaway orders are waiting. Try again in a few minutes.',
  fieldErrors: const {'takeaway': 'busy'},
);
final _notFound = ApiError(code: .notFound, message: 'No such order.');
final _tooLate = ApiError(
  code: .conflict,
  message: 'The order is already further than that.',
);
final _paid = ApiError(
  code: .conflict,
  message: 'Guests have already paid for this order.',
  fieldErrors: const {'payments': 'paid'},
);
final _otherCurrency = ApiError(
  code: .conflict,
  message: 'This table has an open bill in another currency.',
  fieldErrors: const {'bill': 'currency'},
);
