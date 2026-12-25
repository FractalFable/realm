import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart' hide Endpoint;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'fake_besteron.dart';
import 'open_venue.dart';

const _none = EmptyPayload();

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late FakeBesteron besteron;
  late OpenVenue venue;
  late Pool<void> pool;
  late TableDto table;
  late Money price;
  late OrderToken token;
  var canOrder = true;
  setUp(() async {
    besteron = await FakeBesteron.start();
    addTearDown(besteron.close);
    venue = await openVenue(
      postgres,
      environment: {'REALM_MASTER_KEY': base64Encode(.generate(32, (i) => i))},
      publicUrl: Uri.parse('https://example.com'),
      besteron: besteron.address,
      capabilities: () => VenueCapabilities(onlineOrderingEnabled: canOrder),
    );
    pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
  });

  tearDown(() => canOrder = true);

  Future<bool> isOn() async => (await venue.guest.call(
    getVenueBootstrap,
    _none,
  )).valueOrNull!.capabilities.paymentsEnabled;
  Future<void> saveKey([String key = FakeBesteron.key]) => venue.boss.call(
    saveIntegrationKey,
    SaveIntegrationKeyRequest(provider: .payments, key: key),
  );

  /// Saves the key, and orders one item.
  Future<void> order() async {
    await saveKey();
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '12', zone: null),
    );
    final tables = await venue.boss.call(getTables, _none);
    table = tables.valueOrNull!.tables.single;
    final menu = (await venue.guest.call(getMenu, _none)).valueOrNull!;
    final item = menu.categories
        .expand((category) => category.items)
        .firstWhere((item) => item.isAvailable && item.price.minorUnits > 1);
    price = item.price;
    token = .random();
    final placed = await venue.guest.call(
      placeOrder,
      PlaceOrderRequest(
        tableCode: table.code,
        token: token,
        items: [OrderItemRequest(itemId: item.id, quantity: 1)],
        note: null,
        expectedTotal: price,
      ),
    );
    expect(placed.isOk, isTrue);
  }

  Future<ApiResult<StartedOnlinePaymentDto>> start([Money? amount]) =>
      venue.guest.call(
        startOnlinePayment,
        StartOnlinePaymentRequest(
          tokens: [token],
          amount: amount ?? price,
          email: 'guest@example.com',
          languageCode: 'sl',
        ),
      );
  Future<GuestBillDto?> bill() async => (await venue.guest.call(
    getMyBill,
    MyOrdersRequest([token]),
  )).valueOrNull!.bill;
  Future<int> notify(String query) async {
    final client = HttpClient();
    addTearDown(client.close);
    final request = await client.getUrl(
      Uri.parse(
        'http://127.0.0.1:${venue.port}'
        '${OnlinePaymentService.notificationPath}$query',
      ),
    );
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode;
  }

  Future<OpenBillsDto> open() async =>
      (await venue.waiter.call(getOpenBills, _none)).valueOrNull!;

  test('is on once there is a key for a known service', () async {
    expect(await isOn(), isFalse);
    await saveKey('sk-another-service-0123');
    expect(await isOn(), isFalse);
    await saveKey();
    expect(await isOn(), isTrue);
    await venue.boss.call(
      deleteIntegrationKey,
      const IntegrationRequest(.payments),
    );
    expect(await isOn(), isFalse);
  });

  test(
    'a payment that has begun goes on when ordering is turned off',
    () async {
      await order();
      expect((await start()).isOk, isTrue);
      canOrder = false;
      expect(await isOn(), isFalse);
      expect((await start()).errorOrNull?.code, ApiErrorCode.notFound);
      besteron.statuses['transaction-1'] = 'Completed';
      expect(await notify('?transactionId=transaction-1'), 200);
      expect((await open()).bills, isEmpty);
      expect((await bill())!.onlinePayment, OnlinePaymentStatus.paid);
    },
  );

  test('a notification makes the server ask, and closes the bill', () async {
    await order();
    final live = await venue.waiter.listen();
    addTearDown(live.close);
    final events = <Object?>[];
    live.listen(
      (text) => events.add(
        (jsonDecode(text as String) as Map<String, Object?>)['type'],
      ),
    );
    final page = (await start()).valueOrNull!.redirectUrl;
    expect('$page', '${besteron.address}/pay/transaction-1');
    final intent = besteron.intents['transaction-1']!;
    expect(intent['totalAmount'], price.minorUnits);
    expect(intent['description'], 'Example Venue');
    expect(intent['language'], 'SL');
    expect(intent['callback'], {
      'returnUrl': 'https://example.com/t/${table.code.value}',
      'notificationUrl':
          'https://example.com${OnlinePaymentService.notificationPath}',
    });
    expect((await open()).bills.single.isPayingOnline, isTrue);

    // Somebody pretends that it is paid.
    expect(await notify('?transactionId=transaction-1'), 200);
    expect((await bill())!.onlinePayment, OnlinePaymentStatus.pending);
    expect((await open()).bills, hasLength(1));

    besteron.statuses['transaction-1'] = 'Completed';
    final answers = await Future.wait([
      for (var i = 0; i < 4; i++) notify('?transactionId=TRANSACTION-1'),
    ]);
    expect(answers, everyElement(200));
    expect((await open()).bills, isEmpty);
    expect((await open()).moneyBack, isEmpty);
    final paid = await pool.execute('SELECT method FROM payment_events');
    expect(paid.single.single, 'online');
    final mine = (await bill())!;
    expect(
      (mine.due.minorUnits, mine.onlinePayment),
      (0, OnlinePaymentStatus.paid),
    );
    expect(events, contains(billsChangedEvent));

    final before = besteron.checks;
    expect(await notify('?transactionId=transaction-1'), 200);
    expect(besteron.checks, before); // Nothing left to ask.
  });

  test('ignores notifications that say nothing', () async {
    await order();
    for (final query in [
      '',
      '?paymentId=1&eventType=Refunded',
      '?transactionId=',
      '?transactionId=unknown',
      '?transactionId=%00',
      "?transactionId=a'b",
      '?transactionId=${'x' * 101}',
    ]) {
      expect(await notify(query), 200, reason: query);
    }
    expect(besteron.checks, 0);
  });

  test('works without any notification', () async {
    await order();
    await start();
    besteron.statuses['transaction-1'] = 'Completed';
    // Looks at once, because nobody has asked yet.
    expect((await bill())!.onlinePayment, OnlinePaymentStatus.paid);
    expect((await open()).bills, isEmpty);
  });

  test('looks for payments that nobody has heard about', () async {
    await order();
    await start();
    besteron.statuses['transaction-1'] = 'Completed';
    await venue.onlinePayments.checkUnpaid();
    expect(besteron.checks, 0); // Too early.
    await pool.execute(
      "UPDATE online_payments SET started_at = now() - interval '2 minutes'",
    );
    await venue.onlinePayments.checkUnpaid();
    expect((await open()).bills, isEmpty);
  });

  test('only believes an answer about the same payment', () async {
    await order();
    for (final change in [
      {'totalAmount': 1},
      {'currencyCode': 'CZK'},
      {'orderNumber': '0' * 32},
    ]) {
      await start();
      final id = besteron.intents.keys.last;
      besteron.intents[id]!.addAll(change);
      besteron.statuses[id] = 'Completed';
      expect(await notify('?transactionId=$id'), 200);
      expect((await open()).bills, hasLength(1), reason: '$change');
    }
  });

  test('a guest can try again after a refusal', () async {
    await order();
    await start();
    besteron.statuses['transaction-1'] = 'Canceled';
    expect(await notify('?transactionId=transaction-1'), 200);
    expect((await bill())!.onlinePayment, OnlinePaymentStatus.failed);
    expect((await open()).bills.single.isPayingOnline, isFalse);
    expect((await start()).isOk, isTrue);
    expect(besteron.intents, hasLength(2));
  });

  test('says so while the payment service is away', () async {
    await order();
    await start();
    besteron.isDown = true;
    expect(await notify('?transactionId=transaction-1'), 503);
    expect((await bill())!.onlinePayment, OnlinePaymentStatus.pending);
    // The first payment may have arrived, so there is no second one.
    final result = await start();
    expect(result.errorOrNull?.code, ApiErrorCode.serviceUnavailable);
    expect((await open()).bills.single.isPayingOnline, isTrue);
    besteron.isDown = false;
    besteron.statuses['transaction-1'] = 'Completed';
    expect((await start()).errorOrNull?.fieldErrors, {'amount': 'due'});
    expect(besteron.intents, hasLength(1));
    expect((await open()).bills, isEmpty);
  });

  test('a payment without any answer does not stop a guest forever', () async {
    await order();
    await start();
    besteron
      ..intents
          .clear() // Another account does not know it.
      ..nextId = 'transaction-2';
    expect((await start()).isOk, isFalse);
    await pool.execute(
      "UPDATE online_payments SET started_at = now() - interval '31 minutes', "
      "expires_at = now() - interval '16 minutes'",
    );
    expect((await start()).isOk, isTrue);
  });

  test('others can pay when the payment page did not open', () async {
    await order();
    besteron.isDown = true;
    final result = await start();
    expect(result.errorOrNull?.code, ApiErrorCode.serviceUnavailable);
    expect((await open()).bills.single.isPayingOnline, isFalse);

    besteron
      ..isDown = false
      ..nextId = 'x' * 101; // The database has no room for it.
    expect((await start()).isOk, isFalse);
    expect((await open()).bills.single.isPayingOnline, isFalse);
  });

  test('a payment counts even if the admin has changed the key', () async {
    await order();
    await start();
    besteron.statuses['transaction-1'] = 'Completed';
    await saveKey('besteron:43:other:other');
    expect(await notify('?transactionId=transaction-1'), 200);
    expect((await open()).bills, isEmpty);
  });

  test('a payment counts when its key is replaced by a new one', () async {
    await saveKey();
    await order();
    await start();
    besteron
      ..statuses['transaction-1'] = 'Completed'
      ..readSecret = 'fresh';
    expect(await notify('?transactionId=transaction-1'), 503);
    await saveKey('besteron:42:pay:fresh');
    expect(await notify('?transactionId=transaction-1'), 200);
    expect((await open()).bills, isEmpty);
  });

  test('refuses another amount, and too many tries', () async {
    await order();
    final result = await start(
      Money(minorUnits: price.minorUnits - 1, currencyCode: 'EUR'),
    );
    expect(result.errorOrNull?.fieldErrors, {'amount': 'due'});
    expect(besteron.intents, isEmpty);
    for (var i = 0; i < 6; i++) {
      expect((await start()).isOk, isTrue);
    }
    expect((await start()).errorOrNull?.code, ApiErrorCode.rateLimited);
    expect((await open()).bills.single.isPayingOnline, isTrue);
  });

  test('a full pub can pay at once from one address', () async {
    await order();
    for (var i = 0; i < 100; i++) {
      // They have ordered nothing, but the address is not refused.
      final result = await venue.guest.call(
        startOnlinePayment,
        StartOnlinePaymentRequest(
          tokens: [.random()],
          amount: price,
          email: 'guest@example.com',
          languageCode: 'en',
        ),
      );
      expect(result.errorOrNull?.fieldErrors, {'amount': 'due'});
    }
    expect(besteron.intents, isEmpty);
  });

  test('a full pub can wait for its payments at one address', () async {
    // More than the 15 seconds between other questions would allow.
    for (var hundreds = 0; hundreds < 21; hundreds++) {
      final results = await Future.wait([
        for (var i = 0; i < 100; i++)
          venue.guest.call(getMyBill, MyOrdersRequest(const [])),
      ]);
      expect(results.every((result) => result.isOk), isTrue);
    }
  });

  test('a guest cannot make the server ask without end', () async {
    await order();
    for (var i = 0; i < 6; i++) {
      expect((await start()).isOk, isTrue);
    }
    final before = besteron.checks;
    final answers = [
      for (var i = 0; i < 12; i++)
        // In either case, it is the same payment.
        await notify('?transactionId=${i.isEven ? 't' : 'T'}ransaction-6'),
    ];
    expect(answers, [...List.filled(10, 200), 429, 429]);
    expect(besteron.checks, before + 10);
    // Another payment has its own limit.
    expect(await notify('?transactionId=transaction-5'), 200);

    // Looking at the bill asks only about the newest payments.
    await pool.execute('UPDATE online_payments SET checked_at = NULL');
    besteron.statuses['transaction-6'] = 'Completed';
    final beforeBill = besteron.checks;
    expect((await bill())!.onlinePayment, OnlinePaymentStatus.paid);
    expect(besteron.checks, beforeBill + 5);
  });
}
