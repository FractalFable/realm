import 'dart:io';

import 'package:postgres/postgres.dart' hide Endpoint;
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

Money _eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  group('in a venue', () {
    late OpenVenue venue;
    late Pool<void> pool;
    late OnlinePaymentRepository payments;
    late Map<String, TableDto> tables;
    late String item;
    late int price;
    setUp(() async {
      venue = await openVenue(postgres);
      pool = openDatabase(venue.databaseUrl);
      addTearDown(pool.close);
      payments = OnlinePaymentRepository(pool);
      for (final name in ['1', '2']) {
        await venue.boss.call(
          saveTable,
          SaveTableRequest(id: null, name: name, zone: null),
        );
      }
      final list = await venue.boss.call(getTables, _none);
      tables = {for (final t in list.valueOrNull!.tables) t.name: t};
      final menu = (await venue.guest.call(getMenu, _none)).valueOrNull!;
      final any = menu.categories
          .expand((category) => category.items)
          .firstWhere((item) => item.isAvailable && item.price.minorUnits > 1);
      (item, price) = (any.id, any.price.minorUnits);
    });

    /// Orders [quantity] of the item, and gives the order and its token's hash.
    Future<(OrderDto, List<List<int>>)> order(
      String table, {
      int quantity = 1,
    }) async {
      final token = OrderToken.random();
      final result = await venue.guest.call(
        placeOrder,
        PlaceOrderRequest(
          tableCode: tables[table]!.code,
          token: token,
          items: [OrderItemRequest(itemId: item, quantity: quantity)],
          note: null,
          expectedTotal: _eur(price * quantity),
        ),
      );
      return (result.valueOrNull!, [hashSecretToken(token.value)]);
    }

    Future<OpenBillsDto> open() async =>
        (await venue.waiter.call(getOpenBills, _none)).valueOrNull!;
    Future<ApiResult<void>> payCash(int amount) async =>
        await venue.waiter.call(
          recordPayment,
          RecordPaymentRequest(
            key: .random(),
            billId: (await open()).bills.single.id,
            method: .cash,
            amount: _eur(amount),
          ),
        );
    Future<String> start(List<List<int>> who, int amount, String name) async {
      final started = await payments.start(who, _eur(amount));
      final id = started.valueOrNull!.id;
      await payments.setTransaction(id, name);
      return id;
    }

    Future<List<List<Object?>>> events() => pool.execute(
      'SELECT method, amount_minor_units, account_id IS NULL '
      'FROM payment_events ORDER BY id',
    );

    test('a confirmed payment closes the bill, once', () async {
      final (_, me) = await order('1');
      expect(
        (await payments.billOf(me)).bill,
        GuestBillDto(total: _eur(price), due: _eur(price)),
      );
      final started = (await payments.start(me, _eur(price))).valueOrNull!;
      expect(started.tableCode, tables['1']!.code);
      expect((await payments.billOf(me)).bill!.onlinePayment?.name, 'pending');
      expect((await open()).bills.single.isPayingOnline, isTrue);

      await payments.setTransaction(started.id, 'a');
      final unpaid = (await payments.unpaid('a'))!;
      expect((unpaid.id, unpaid.amount), (started.id, _eur(price)));
      final news = await Future.wait([
        for (var i = 0; i < 5; i++) payments.settle(started.id),
      ]);
      expect(news.where((isNews) => isNews), hasLength(1));
      expect(await events(), [
        ['online', price, true],
      ]);
      expect((await open()).bills, isEmpty);
      expect((await open()).moneyBack, isEmpty);
      expect(
        (await payments.billOf(me)).bill,
        GuestBillDto(total: _eur(price), due: _eur(0), onlinePayment: .paid),
      );
      await payments.fail(started.id); // Never goes back.
      expect((await payments.billOf(me)).bill!.onlinePayment?.name, 'paid');
      expect(await payments.unpaid('a'), isNull);
    });

    test('only what is due can be paid, and only by one guest', () async {
      final (_, me) = await order('1');
      final (_, friend) = await order('1');
      Future<Map<String, String>?> refusal(
        List<List<int>> who,
        int amount,
      ) async =>
          (await payments.start(who, _eur(amount))).errorOrNull?.fieldErrors;

      expect(await refusal(me, price), {'amount': 'due'});
      expect(await refusal([List.filled(32, 0)], price), {'amount': 'due'});
      final first = await start(me, price * 2, 'a');
      expect(await refusal(friend, price * 2), {'payment': 'pending'});
      await start(me, price * 2, 'b'); // Came back from the payment page.
      expect(await refusal(friend, price * 2), {'payment': 'pending'});
      await pool.execute('''
UPDATE online_payments SET started_at = started_at - interval '1 hour',
  expires_at = expires_at - interval '1 hour' ''');
      expect((await payments.billOf(me)).bill!.onlinePayment?.name, 'failed');
      expect((await open()).bills.single.isPayingOnline, isFalse);
      expect(await refusal(friend, price * 2), isNull);

      // The money still counts if the service says so in the end.
      expect(await payments.settle(first), isTrue);
      expect((await events()).single, ['online', price * 2, true]);
    });

    test('money that was no longer due is given back', () async {
      final (_, me) = await order('1', quantity: 2);
      final id = await start(me, price * 2, 'a');
      expect((await payCash(price)).isOk, isTrue);
      expect(await payments.settle(id), isTrue);
      expect(await events(), [
        ['cash', price, false],
        ['online', price, true],
      ]);
      expect((await open()).bills, isEmpty);
      final owed = (await open()).moneyBack.single;
      expect((owed.table.name, owed.amount), ('1', _eur(price)));

      Future<ApiResult<void>> finish(String id) =>
          venue.waiter.call(finishMoneyBack, FinishMoneyBackRequest(id));
      for (final unknown in ['x', '00000000-0000-0000-0000-000000000000']) {
        final result = await finish(unknown);
        expect(result.errorOrNull?.code, ApiErrorCode.notFound);
      }
      expect((await finish(owed.id)).isOk, isTrue);
      expect((await finish(owed.id)).isOk, isTrue); // Twice is once.
      expect((await open()).moneyBack, isEmpty);
      final signedOut = await venue.guest.call(
        finishMoneyBack,
        FinishMoneyBackRequest(owed.id),
      );
      expect(signedOut.errorOrNull?.code, ApiErrorCode.unauthorized);
    });

    test('money for a bill that is closed is all given back', () async {
      final (_, me) = await order('1');
      final id = await start(me, price, 'a');
      expect((await payCash(price)).isOk, isTrue);
      expect(await payments.settle(id), isTrue);
      expect(await events(), hasLength(1));
      expect((await open()).moneyBack.single.amount, _eur(price));
    });

    test('a payment follows the bill to another table', () async {
      final (mine, me) = await order('1');
      await order('2');
      final id = await start(me, price, 'a');
      final from = (await open()).bills.first;
      final moved = await venue.waiter.call(
        moveBill,
        MoveToTableRequest(from.id, tableId: tables['2']!.id),
      );
      expect(moved.isOk, isTrue);
      expect(await payments.settle(id), isTrue);
      final bill = (await open()).bills.single;
      expect(
        (bill.due, bill.payments.single.method.name),
        (_eur(price), 'online'),
      );
      expect(bill.orders.map((order) => order.id), contains(mine.id));
    });

    for (final withCancelled in [false, true]) {
      test(
        'a payment follows the last order of a bill, '
        '${withCancelled ? 'also past a cancelled one' : 'which goes'}',
        () async {
          if (withCancelled) {
            final (gone, _) = await order('1');
            await venue.waiter.call(
              setOrderStatus,
              SetOrderStatusRequest(gone.id, status: .cancelled),
            );
          }
          final (mine, me) = await order('1');
          final id = await start(me, price, 'a');
          final moved = await venue.waiter.call(
            moveOrder,
            MoveToTableRequest(mine.id, tableId: tables['2']!.id),
          );
          expect(moved.isOk, isTrue);
          expect(await payments.settle(id), isTrue);
          expect((await open()).bills, isEmpty);
          expect((await open()).moneyBack, isEmpty);
          expect(await events(), hasLength(1));
        },
      );
    }

    test('tells how the newest payment is doing', () async {
      final (_, me) = await order('1');
      final first = await start(me, price, 'a');
      final (_, friend) = await order('1');
      expect(await payments.settle(first), isTrue);
      Future<GuestBillDto> bill() async =>
          (await payments.billOf(friend)).bill!;
      expect((await bill()).onlinePayment, OnlinePaymentStatus.paid);
      expect((await bill()).due, _eur(price));
      final second = await start(friend, price, 'b');
      expect((await bill()).onlinePayment, OnlinePaymentStatus.pending);
      await payments.fail(second);
      expect((await bill()).onlinePayment, OnlinePaymentStatus.failed);
      expect((await payCash(price)).isOk, isTrue);
      expect((await bill()).onlinePayment, OnlinePaymentStatus.paid);
    });

    test('asks about unpaid payments less and less often', () async {
      final (_, me) = await order('1');
      await start(me, price, 'a');
      Future<int> now() async => (await payments.unpaidNow()).length;
      Future<void> age(String started, String checked) => pool.execute('''
UPDATE online_payments SET started_at = now() - interval '$started',
  expires_at = now() - interval '$started' + interval '15 minutes',
  checked_at = now() - interval '$checked' ''');

      expect(await now(), 0);
      expect(await payments.unpaidOf(me), hasLength(1));
      expect(await payments.unpaidOf(me), isEmpty); // Just asked.
      await age('5 minutes', '61 seconds');
      expect(await now(), 1);
      expect(await now(), 0);
      await age('5 hours', '29 minutes');
      expect(await now(), 0);
      await age('5 hours', '31 minutes');
      expect(await now(), 1);
      await age('25 hours', '10 hours');
      expect(await now(), 0);
      expect(await payments.unpaidOf(me), isEmpty);
      expect(await payments.unpaid('a'), isNotNull); // The service is late.
    });

    test('the database refuses payments that make no sense', () async {
      final (_, me) = await order('1');
      final id = await start(me, price, 'a');
      final account = await pool.execute('SELECT id::text FROM accounts');
      for (final (method, who) in [
        ('online', "'${account.first.first}'"),
        ('cash', 'NULL'),
      ]) {
        await expectLater(
          pool.execute('''
INSERT INTO payment_events (key, bill_id, method, amount_minor_units, account_id)
SELECT 'AAAAAAAAAAAAAAAAAAAAAA', id, '$method', 1, $who FROM bills'''),
          throwsA(isA<ServerException>()),
        );
      }
      for (final change in [
        "status = 'paid'",
        'excess_minor_units = 1',
        "status = 'paid', paid_at = now(), excess_minor_units = ${price + 1}",
        'returned_at = now()',
      ]) {
        await expectLater(
          pool.execute("UPDATE online_payments SET $change WHERE id = '$id'"),
          throwsA(isA<ServerException>()),
          reason: change,
        );
      }
    });
  });

  test('payments from before stay as they are', () async {
    final before = Directory.systemTemp.createTempSync('tavern_migrations_');
    addTearDown(() => before.deleteSync(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0014') < 0) {
        file.copySync('${before.path}/$name');
      }
    }
    final url = postgres.url(await postgres.createDatabase());
    final pool = openDatabase(url);
    addTearDown(pool.close);
    final auth = authMigrations(
      Directory('../../packages/realm_auth/migrations'),
    );
    await migrate(pool, [
      auth,
      MigrationSource.fromDirectory('tavern', before),
    ]);
    await pool.executeAll('''
INSERT INTO accounts (email, role) VALUES ('ana@example.com', 'member');
INSERT INTO bills (currency_code, closed_at) VALUES ('EUR', now());
INSERT INTO payment_events (key, bill_id, method, amount_minor_units, account_id)
  SELECT 'AAAAAAAAAAAAAAAAAAAAAA', b.id, 'cash', 380, a.id
  FROM bills b, accounts a;''');
    await migrate(pool, [
      auth,
      MigrationSource.fromDirectory('tavern', Directory('migrations')),
    ]);
    final rows = await pool.execute(
      'SELECT method, amount_minor_units, account_id IS NOT NULL '
      'FROM payment_events',
    );
    expect(rows.single, ['cash', 380, true]);
    await expectLater(
      pool.execute('DELETE FROM payment_events'),
      throwsA(isA<ServerException>()),
    );
  });
}
