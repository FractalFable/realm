import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart' show Pool;
import 'package:realm_auth/realm_auth.dart' show hashSecretToken;
import 'package:realm_core/realm_core.dart' show ServiceKey;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'open_venue.dart';

const _none = EmptyPayload();

/// Stands in for eBlagajna. Keeps the sales that it gets.
class _FakeTill(final HttpServer _server) {
  final List<Object?> sales = [];

  /// What it answers to a sale.
  int status = 200;

  String get key => ServiceKey('eblagajna', [
    'http://127.0.0.1:${_server.port}',
    'venue-1',
    'client',
    'secret',
  ]).encode();

  static Future<_FakeTill> start() async {
    final till = _FakeTill(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    till._server.listen(till._handle);
    addTearDown(() => till._server.close(force: true));
    return till;
  }

  Future<void> _handle(HttpRequest request) async {
    final body = await utf8.decodeStream(request);
    final reply = switch (request.uri.pathSegments.last) {
      'token' => {'access_token': 'x', 'expires_in': 3600},
      'articles' => {
        'results': [
          {'id': 42, 'name': 'Beer'},
          {'id': 42, 'name': 'Beer'},
        ],
      },
      'payment_methods' => {
        'results': [
          {'payment_method_id': 1, 'name': 'Cash'},
          {'payment_method_id': 2, 'name': 'Card'},
        ],
      },
      'orders' => {
        'results': [
          {'id': 'sale-${sales.length}'},
        ],
      },
      _ => {
        'additional': {'zoi': 'z', 'eor': 'e'},
      },
    };
    if (request.uri.pathSegments.last == 'orders') {
      sales.add(jsonDecode(body));
      request.response.statusCode = status;
    }
    request.response.write(jsonEncode(reply));
    await request.response.close();
  }
}

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late _FakeTill till;
  late OpenVenue venue;
  late Pool<void> pool;
  late MenuItemDto item;
  Future<void> open({bool hasKey = true}) async {
    till = await _FakeTill.start();
    venue = await openVenue(
      postgres,
      environment: {if (hasKey) 'POS_FISCAL_API_KEY': till.key},
    );
    pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '1', zone: null),
    );
    item = (await venue.guest.call(getMenu, _none)).valueOrNull!.categories
        .expand((category) => category.items)
        .firstWhere((item) => item.isAvailable && item.price.minorUnits > 0);
  }

  FiscalSettingsDto settings({
    bool isOn = true,
    String? article = '42',
    String? online,
  }) => FiscalSettingsDto(
    onlineMethodId: online,
    isOn: isOn,
    cashMethodId: '1',
    cardMethodId: '2',
    articleIds: {item.id: ?article},
  );
  Future<FiscalSettingsDto> saved() async =>
      (await venue.boss.call(getFiscalSetup, _none)).valueOrNull!.settings;
  Future<ApiResult<void>> save(
    Browser who,
    FiscalSettingsDto settings, {
    FiscalSettingsDto? before,
  }) async => await who.call(
    saveFiscalSettings,
    SaveFiscalSettingsRequest(settings, before: before ?? await saved()),
  );

  /// Sells one item, and has the guest pay [online] units of it.
  Future<void> sell({int online = 0, String? pickupName}) async {
    final token = OrderToken.random();
    final tables = await venue.boss.call(getTables, _none);
    final order = await venue.guest.call(
      placeOrder,
      PlaceOrderRequest(
        tableCode: pickupName == null
            ? tables.valueOrNull!.tables.single.code
            : null,
        pickupName: pickupName,
        token: token,
        items: [OrderItemRequest(itemId: item.id, quantity: 1)],
        note: null,
        expectedTotal: item.price,
      ),
    );
    expect(order.isOk, isTrue);
    final bills = await venue.waiter.call(getOpenBills, _none);
    final cash = item.price.minorUnits - online;
    Money euros(int units) => Money(minorUnits: units, currencyCode: 'EUR');
    if (cash > 0) {
      final paid = await venue.waiter.call(
        recordPayment,
        RecordPaymentRequest(
          key: .random(),
          billId: bills.valueOrNull!.bills.single.id,
          method: .cash,
          amount: euros(cash),
        ),
      );
      expect(paid.isOk, isTrue);
    }
    if (online > 0) {
      final payments = OnlinePaymentRepository(pool);
      final started = await payments.start([
        hashSecretToken(token.value),
      ], euros(online));
      final id = started.valueOrNull!.id;
      await payments.setTransaction(id, id);
      expect(await payments.settle(id), isTrue);
    }
  }

  Future<FiscalReceiptsDto> receipts() async =>
      (await venue.waiter.call(getFiscalReceipts, _none)).valueOrNull!;
  Future<void> work() => venue.database.fiscalWorker.runOnce();
  Future<ApiResult<void>> retry({
    bool isNotInTill = false,
    FiscalReceiptDto? seen,
  }) async {
    final receipt = seen ?? (await receipts()).receipts.first;
    return await venue.waiter.call(
      retryFiscalReceipt,
      RetryFiscalReceiptRequest(
        receipt.billId,
        version: receipt.version,
        isNotInTill: isNotInTill,
      ),
    );
  }

  Future<ApiResult<void>> byHand([FiscalReceiptDto? seen]) async {
    final receipt = seen ?? (await receipts()).receipts.first;
    return await venue.waiter.call(
      finishFiscalReceiptByHand,
      FiscalReceiptByHandRequest(receipt.billId, version: receipt.version),
    );
  }

  void expectError(
    ApiResult<Object?> result,
    ApiErrorCode code, [
    Map<String, String>? fields,
  ]) {
    expect(result.errorOrNull?.code, code);
    if (fields != null) {
      expect(result.errorOrNull?.fieldErrors, fields);
    }
  }

  test('an admin sets the till up, and it gets the next bill', () async {
    await open();
    final setup = (await venue.boss.call(getFiscalSetup, _none)).valueOrNull!;
    expect(setup.problem, isNull);
    expect(setup.lastSalesDay, isNull);
    await pool.executeAll(
      '''
INSERT INTO till_days (day, till_hash, currency_code, is_complete)
  VALUES ('2026-12-21', sha256('127.0.0.1/venue-1'), 'EUR', true),
    ('2026-12-22', sha256('127.0.0.1/venue-1'), 'EUR', false),
    ('2026-12-23', sha256('another'), 'EUR', true);
INSERT INTO till_hours VALUES ('2026-12-21', 18, 1, 380), ('2026-12-23', 18, 1, 380);''',
    );
    expect(
      (await venue.boss.call(getFiscalSetup, _none)).valueOrNull!.lastSalesDay,
      // Nothing was sold on the next, and then it was another till.
      DateTime.utc(2026, 12, 21),
    );
    expect(setup.settings.isOn, isFalse);
    expect(setup.articles, const [TillEntryDto(id: '42', name: 'Beer')]);
    expect(setup.paymentMethods.map((method) => method.name), ['Cash', 'Card']);

    expect((await save(venue.boss, settings())).isOk, isTrue);
    expect(await saved(), settings());
    await sell();
    final waiting = await receipts();
    expect(waiting.isOn, isTrue);
    expect(waiting.receipts.single.status, FiscalStatus.queued);
    expect(waiting.receipts.single.total, item.price);
    expect(waiting.receipts.single.tableName, '1');
    expect(waiting.receipts.single.isTakeaway, isFalse);
    await work();
    expect(till.sales, hasLength(1));
    expect((await receipts()).receipts.single.status, FiscalStatus.issued);

    // There is nothing left to decide.
    for (final result in [await retry(isNotInTill: true), await byHand()]) {
      expectError(result, .conflict, {'status': 'changed'});
    }
  });

  test('a takeaway order gets a receipt, without the name', () async {
    await open();
    await save(venue.boss, settings());
    await sell(pickupName: 'Eva');
    await work();
    final receipt = (await receipts()).receipts.single;
    expect(receipt.status, FiscalStatus.issued);
    expect((receipt.tableName, receipt.isTakeaway), ('Eva', true));
    expect(jsonEncode(till.sales.single), isNot(contains('Eva')));
    expect(till.sales.single, containsPair('name', startsWith('#')));

    final paid = await venue.waiter.call(
      getPaidBills,
      const PaidBillsRequest(),
    );
    final payment = paid.valueOrNull!.bills.single.payments.single;
    await venue.waiter.call(undoPayment, UndoPaymentRequest(payment.id!));
    final correction = (await receipts()).corrections.single;
    expect((correction.tableName, correction.isTakeaway), ('Eva', true));
  });

  test('setting an article sends the bills that waited for it', () async {
    await open();
    await save(venue.boss, settings(article: null));
    await sell();
    await work();
    final stopped = (await receipts()).receipts.single;
    expect(
      (stopped.problem, stopped.detail),
      (FiscalProblem.articles, item.id),
    );
    await save(venue.boss, settings());
    await work();
    expect((await receipts()).receipts.single.status, FiscalStatus.issued);
  });

  test('money from online is on the receipt once an admin says how', () async {
    await open();
    await save(venue.boss, settings());
    final price = item.price.minorUnits;
    await sell(online: price);
    await sell(online: price - 1);
    await work();
    expect(till.sales, isEmpty);
    expect([
      for (final r in (await receipts()).receipts) (r.status, r.problem),
    ], List.filled(2, (FiscalStatus.stopped, FiscalProblem.mixedPayment)));

    expect((await save(venue.boss, settings(online: '3'))).isOk, isTrue);
    expect(await saved(), settings(online: '3'));
    await work();
    expect([
      for (final r in (await receipts()).receipts) r.status,
    ], List.filled(2, FiscalStatus.issued));
    expect(
      [
        for (final sale in till.sales)
          if (sale case {'payments': final List<Object?> payments}) payments,
      ],
      unorderedEquals([
        [
          {'payment_id': 3, 'price': price / 100},
        ],
        [
          {'payment_id': 1, 'price': 0.01},
          {'payment_id': 3, 'price': (price - 1) / 100},
        ],
      ]),
    );
    expectError(
      await save(venue.boss, settings(online: 'ž')),
      .validationFailed,
    );
  });

  test('two ways to pay that are one in the till are one payment', () async {
    await open();
    await save(venue.boss, settings(online: '1'));
    await sell(online: 1);
    await work();
    expect(till.sales.single, {
      ...till.sales.single! as Map<String, Object?>,
      'payments': [
        {'payment_id': 1, 'price': item.price.minorUnits / 100},
      ],
    });
  });

  test('a sale that may be in the till needs a look there first', () async {
    await open();
    await save(venue.boss, settings());
    till.status = 500;
    await sell();
    await work();
    expect((await receipts()).receipts.single.problem, FiscalProblem.unclear);

    // Saving the settings is no reason to send it again.
    await save(venue.boss, settings());
    await work();
    expect(till.sales, hasLength(1));
    expectError(await retry(), .conflict, {'isNotInTill': 'required'});
    await work();
    expect(till.sales, hasLength(1));

    till.status = 200;
    expect((await retry(isNotInTill: true)).isOk, isTrue);
    await work();
    expect(till.sales, hasLength(2));
    final rows = await pool.execute(
      '''
SELECT status, email FROM fiscal_receipts JOIN accounts a ON a.id = account_id''',
    );
    expect(rows.single, ['issued', 'ana@example.com']);
  });

  test('looking in the till counts for one try only', () async {
    await open();
    await save(venue.boss, settings());
    till.status = 500;
    await sell();
    await work();
    final seen = (await receipts()).receipts.single;
    expect((await retry(isNotInTill: true, seen: seen)).isOk, isTrue);
    await work();
    // Somebody else looked before the second try, and answers now.
    expectError(await retry(isNotInTill: true, seen: seen), .conflict, {
      'status': 'changed',
    });
    await work();
    expect(till.sales, hasLength(2));
  });

  test('new settings also reach bills that a worker has already', () async {
    await open();
    await save(venue.boss, settings(article: null));
    await sell();
    final queue = FiscalQueueRepository(pool);
    final claim = (await queue.claim())!;
    final old = await queue.sale(claim.billId);
    await save(venue.boss, settings());
    await queue.stop(claim, old.problem!, old.detail);
    await work();
    expect((await receipts()).receipts.single.status, FiscalStatus.issued);
  });

  test('an old screen cannot undo what another admin has set', () async {
    await open();
    final before = await saved();
    expect((await save(venue.boss, settings())).isOk, isTrue);
    // The answer got lost, so it is sent once more.
    expect((await save(venue.boss, settings(), before: before)).isOk, isTrue);
    expectError(
      await save(venue.boss, settings(isOn: false), before: before),
      .conflict,
      {'settings': 'changed'},
    );
    expect(await saved(), settings());
  });

  test('a new key leaves what is under way alone', () async {
    await open();
    String? key = till.key;
    final current = EblagajnaTill(
      () async => key,
      watch: (_) => ServiceWatch(),
    );
    addTearDown(current.close);
    final before = (await current.current())!;
    key = '${till.key}2';
    expect(await current.current(), isNotNull);
    expect(await before.articles(), isNotEmpty);
    key = null;
    expect(await current.current(), isNull);
  });

  test('staff can make a receipt by hand', () async {
    await open();
    await save(venue.boss, settings());
    till.status = 400;
    await sell();
    final old = (await receipts()).receipts.single;
    await work();
    // The till has been asked since this screen was fetched.
    expectError(await byHand(old), .conflict, {'status': 'changed'});
    expect((await receipts()).receipts.single.problem, FiscalProblem.refused);
    expect((await byHand()).isOk, isTrue);
    await work();
    expect(till.sales, hasLength(1));
    expect((await receipts()).receipts.single.status, FiscalStatus.byHand);

    // Not while the till is being asked.
    await sell();
    await pool.execute(
      "UPDATE fiscal_receipts SET status = 'sending' WHERE status = 'queued'",
    );
    expectError(await byHand(), .conflict);
    expectError(await retry(isNotInTill: true), .conflict);
    for (final id in ['x', '00000000-0000-0000-0000-000000000000']) {
      expectError(
        await venue.waiter.call(
          finishFiscalReceiptByHand,
          FiscalReceiptByHandRequest(id, version: 1),
        ),
        .notFound,
      );
    }
  });

  test('only staff see receipts, and only admins set the till up', () async {
    await open();
    expectError(
      await venue.guest.call(getFiscalReceipts, _none),
      .unauthorized,
    );
    const request = FiscalReceiptByHandRequest('x', version: 1);
    expectError(
      await venue.guest.call(finishFiscalReceiptByHand, request),
      .unauthorized,
    );
    expectError(
      await venue.guest.call(
        retryFiscalReceipt,
        const RetryFiscalReceiptRequest('x', version: 1, isNotInTill: true),
      ),
      .unauthorized,
    );
    for (final (who, code) in [
      (venue.guest, ApiErrorCode.unauthorized),
      (venue.waiter, ApiErrorCode.forbidden),
    ]) {
      expectError(await who.call(getFiscalSetup, _none), code);
      expectError(await save(who, settings()), code);
    }
  });

  test('refuses settings that cannot work', () async {
    await open(hasKey: false);
    final setup = (await venue.boss.call(getFiscalSetup, _none)).valueOrNull!;
    expect(setup.lastSalesDay, isNull);
    expect(setup.problem, FiscalProblem.credentials);
    expectError(await save(venue.boss, settings()), .conflict, {
      'key': 'missing',
    });
    expect((await save(venue.boss, settings(isOn: false))).isOk, isTrue);
    for (final id in ['', 'two words', 'x' * 65]) {
      expectError(
        await save(venue.boss, settings(isOn: false, article: id)),
        .validationFailed,
      );
    }
  });

  test('keeps the articles of items that are off the menu for now', () async {
    await open();
    await pool.execute("INSERT INTO fiscal_articles VALUES ('away', '9')");
    await save(venue.boss, settings());
    await save(venue.boss, settings(article: null));
    final setup = (await venue.boss.call(getFiscalSetup, _none)).valueOrNull!;
    expect(setup.settings.articleIds, {'away': '9'});
  });

  test('reads a key with or without the start of the address', () {
    String key(String server, [String name = 'eblagajna']) =>
        ServiceKey(name, [server, 'b', 'c', 's']).encode();
    for (final server in ['till.example.com', 'https://till.example.com/v1/']) {
      final account = EblagajnaTill.accountIn(key(server))!;
      expect('${account.server}', 'https://till.example.com');
    }
    for (final bad in [
      'just-a-secret',
      key('till.example.com', 'other'),
      key('http://till.example.com'),
      key('https://'),
      ServiceKey('eblagajna', ['till.example.com', 'b', 'c']).encode(),
    ]) {
      expect(EblagajnaTill.accountIn(bad), isNull);
    }
  });
}
