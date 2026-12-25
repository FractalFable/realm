import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

const _none = EmptyPayload();

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test('a bill that closes queues one receipt, if the till is on', () async {
    final venue = await openVenue(postgres);
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '1', zone: null),
    );
    final table = (await venue.boss.call(
      getTables,
      _none,
    )).valueOrNull!.tables.single;
    final item = (await venue.guest.call(getMenu, _none))
        .valueOrNull!
        .categories
        .expand((category) => category.items)
        .firstWhere((item) => item.isAvailable && item.price.minorUnits > 1);

    Future<BillDto> open() async {
      await venue.guest.call(
        placeOrder,
        PlaceOrderRequest(
          tableCode: table.code,
          token: .random(),
          items: [OrderItemRequest(itemId: item.id, quantity: 1)],
          note: null,
          expectedTotal: item.price,
        ),
      );
      final result = await venue.waiter.call(getOpenBills, _none);
      return result.valueOrNull!.bills.single;
    }

    Future<void> pay(BillDto bill, int units) async {
      final result = await venue.waiter.call(
        recordPayment,
        RecordPaymentRequest(
          key: .random(),
          billId: bill.id,
          method: .cash,
          amount: Money(minorUnits: units, currencyCode: bill.due.currencyCode),
        ),
      );
      expect(result.isOk, isTrue);
    }

    Future<List<Object?>> queued() async => [
      for (final row in await pool.execute(
        'SELECT bill_id::text, status FROM fiscal_receipts ORDER BY queued_at',
      ))
        '${row[0]} ${row[1]}',
    ];

    final before = await open();
    await pay(before, before.due.minorUnits);
    expect(await queued(), isEmpty, reason: 'It is off at first.');

    await pool.execute(
      "UPDATE fiscal_settings SET is_on = true, cash_method_id = '1', "
      "card_method_id = '2'",
    );
    final bill = await open();
    await pay(bill, 1);
    expect(await queued(), isEmpty, reason: 'The bill is still open.');
    await pay(bill, bill.due.minorUnits - 1);
    expect(await queued(), ['${bill.id} queued']);

    // The till may have this one from before the backup was restored.
    final restored = await open();
    await pool.execute('INSERT INTO last_restore (restored_at) VALUES (now())');
    await pay(restored, restored.due.minorUnits);
    expect(await queued(), ['${bill.id} queued', '${restored.id} stopped']);
    final receipts = await venue.waiter.call(getFiscalReceipts, _none);
    expect(
      receipts.valueOrNull!.receipts
          .singleWhere((receipt) => receipt.billId == restored.id)
          .problem,
      FiscalProblem.unclear,
    );

    // Nor does moving such an order to a new bill make it new.
    final moved = await open();
    await pool.execute('UPDATE last_restore SET restored_at = now()');
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '2', zone: null),
    );
    final other = (await venue.boss.call(
      getTables,
      _none,
    )).valueOrNull!.tables.singleWhere((table) => table.name == '2');
    final move = await venue.waiter.call(
      moveOrder,
      MoveToTableRequest(moved.orders.single.id, tableId: other.id),
    );
    expect(move.isOk, isTrue);
    final target = (await venue.waiter.call(
      getOpenBills,
      _none,
    )).valueOrNull!.bills.single;
    await pay(target, target.due.minorUnits);
    expect((await queued()).last, '${target.id} stopped');

    final later = await open();
    await pay(later, later.due.minorUnits);
    expect((await queued()).last, '${later.id} queued');

    // A cancelled order also closes a bill, but nobody paid.
    final free = await open();
    final cancelled = await venue.waiter.call(
      setOrderStatus,
      SetOrderStatusRequest(free.orders.single.id, status: .cancelled),
    );
    expect(cancelled.isOk, isTrue);
    expect(await queued(), hasLength(4));
  });

  test('bills from before get no receipt', () async {
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0011') < 0) {
        file.copySync('${old.path}/$name');
      }
    }
    final pool = openDatabase(postgres.url(await postgres.createDatabase()));
    addTearDown(pool.close);
    final auth = authMigrations(
      Directory('../../packages/realm_auth/migrations'),
    );
    await migrate(pool, [auth, MigrationSource.fromDirectory('tavern', old)]);
    await pool.execute(
      "INSERT INTO bills (currency_code, closed_at) VALUES ('EUR', now())",
    );
    await migrate(pool, [
      auth,
      MigrationSource.fromDirectory('tavern', Directory('migrations')),
    ]);
    final rows = await pool.execute('''
SELECT (SELECT count(*) FROM bills), (SELECT count(*) FROM fiscal_receipts),
  is_on FROM fiscal_settings''');
    expect(rows.single, [1, 0, false]);
    // Turning it on without knowing the ways to pay is not possible.
    await expectLater(
      pool.execute('UPDATE fiscal_settings SET is_on = true'),
      throwsA(isA<ServerException>()),
    );
  });

  test('a sale has to add up', () {
    FiscalSale sale(int paid) => FiscalSale(
      name: '1',
      reference: 'x',
      currencyCode: 'EUR',
      lines: const [(articleId: '7', quantity: 2, unitPrice: 380)],
      payments: [(methodId: '1', amount: paid)],
    );
    expect(sale(760).total, 760);
    expect(() => sale(759), throwsArgumentError);
  });
}
