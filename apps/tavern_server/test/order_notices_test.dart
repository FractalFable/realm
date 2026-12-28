import 'dart:convert';

import 'package:postgres/postgres.dart' hide Endpoint;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:realm_web_push/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

const _none = EmptyPayload();
final _masterKey = base64.encode(List.generate(32, (i) => i));

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late TestPushService service;
  late TestPushBrowser phone;
  late OpenVenue venue;
  late Pool<void> pool;
  late MenuItemDto item;
  setUp(() async {
    service = await TestPushService.start();
    addTearDown(service.stop);
    phone = TestPushBrowser();
    venue = await openVenue(
      postgres,
      environment: {'REALM_MASTER_KEY': _masterKey},
      publicUrl: Uri.parse('https://example.com'),
      http: service.client(),
    );
    pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    final menu = (await venue.guest.call(getMenu, _none)).valueOrNull!;
    item = menu.categories
        .expand((category) => category.items)
        .firstWhere((item) => item.isAvailable && item.price.minorUnits > 1);
  });

  /// Orders to take away, or at the table with this [code].
  Future<({OrderToken token, OrderDto order})> order({TableCode? code}) async {
    final token = OrderToken.random();
    final result = await venue.guest.call(
      placeOrder,
      PlaceOrderRequest(
        tableCode: code,
        pickupName: code == null ? 'Eva' : null,
        token: token,
        items: [OrderItemRequest(itemId: item.id, quantity: 1)],
        note: null,
        expectedTotal: item.price,
      ),
    );
    return (token: token, order: result.valueOrNull!);
  }

  Future<ApiResult<void>> start(
    List<OrderToken> tokens, {
    TestPushBrowser? browser,
    GuestLanguage language = .en,
  }) {
    final TestPushBrowser(:endpoint, :p256dh, :auth) = browser ?? phone;
    return venue.guest.call(
      startOrderNotices,
      OrderNoticesRequest(
        tokens: tokens,
        browser: PushSubscriptionDto(
          endpoint: endpoint,
          p256dh: p256dh,
          auth: auth,
        ),
        language: language,
      ),
    );
  }

  Future<void> move(OrderDto order, OrderStatus status) async {
    final result = await venue.waiter.call(
      setOrderStatus,
      SetOrderStatusRequest(order.id, status: status),
    );
    expect(result.isOk, isTrue);
  }

  /// What the phone has heard since the last time, once nothing more comes.
  Future<List<Object?>> heard({int atLeast = 0}) async {
    for (var i = 0; service.messages.length < atLeast; i++) {
      expect(i, lessThan(200), reason: 'waited too long');
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final texts = [
      for (final (endpoint: _, :body) in service.messages)
        jsonDecode(phone.decrypt(body)),
    ];
    service.messages.clear();
    return texts;
  }

  Future<int> waiting() async {
    final rows = await pool.execute('SELECT count(*)::int4 FROM order_notices');
    return rows.single.single! as int;
  }

  test('a guest hears once that the order is ready, and no name', () async {
    final (:token, order: placed) = await order();
    expect((await start([token], language: .sl)).isOk, isTrue);
    await move(placed, .accepted);
    expect(await heard(), isEmpty);
    await move(placed, .ready);
    expect(await heard(atLeast: 1), [
      {'order': placed.number, 'status': 'ready', 'language': 'sl'},
    ]);
    await order(); // Another change of an order.
    expect(await heard(), isEmpty);
    await move(placed, .served);
    expect(await heard(), isEmpty);
    expect(await waiting(), 0);
  });

  test('also when the kitchen makes the last part', () async {
    final (:token, order: placed) = await order();
    await start([token]);
    final tickets = await venue.waiter.call(getOpenTickets, _none);
    for (final ticket in tickets.valueOrNull!.tickets) {
      final done = await venue.waiter.call(
        finishTicket,
        FinishTicketRequest(placed.id, station: ticket.station),
      );
      expect(done.isOk, isTrue);
    }
    expect(await heard(atLeast: 1), [
      {'order': placed.number, 'status': 'ready', 'language': 'en'},
    ]);
  });

  test('a guest hears that the order is cancelled, in both ways', () async {
    final first = await order();
    final second = await order();
    await start([first.token, second.token]);
    await move(first.order, .cancelled);
    await heard(atLeast: 1);
    final removed = await venue.waiter.call(
      removeOrderItem,
      RemoveOrderItemRequest(
        orderId: second.order.id,
        position: 0,
        seen: 1,
        quantity: 1,
      ),
    );
    expect(removed.isOk, isTrue);
    expect(await heard(atLeast: 1), [
      {'order': second.order.number, 'status': 'cancelled', 'language': 'en'},
    ]);
    expect(await waiting(), 0);
  });

  test('says nothing after the guest has stopped it', () async {
    final (:token, order: placed) = await order();
    await start([token]);
    await venue.guest.call(stopOrderNotices, MyOrdersRequest([token]));
    await move(placed, .ready);
    expect(await heard(), isEmpty);
  });

  test('is only for takeaway orders that are not over', () async {
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '12', zone: null),
    );
    final tables = await venue.boss.call(getTables, _none);
    final atTable = await order(code: tables.valueOrNull!.tables.single.code);
    final over = await order();
    await move(over.order, .served);
    final result = await start([atTable.token, over.token, .random()]);
    expect(result.isOk, isTrue);
    expect(await waiting(), 0);
  });

  test('the newest browser and language count', () async {
    final (:token, order: placed) = await order();
    await start([token], browser: TestPushBrowser());
    await start([token], language: .de);
    await move(placed, .ready);
    expect(await heard(atLeast: 1), [
      {'order': placed.number, 'status': 'ready', 'language': 'de'},
    ]);
  });

  test('two that look at the same time send it once', () async {
    final (:token, order: placed) = await order();
    await start([token]);
    await pool.execute(
      "UPDATE order_notices SET news = 'ready', news_at = now()",
    );
    await [for (var i = 0; i < 4; i++) venue.database.orderNotices.sendNews()]
        .wait;
    expect(await heard(), hasLength(1));
    expect(placed.status, OrderStatus.placed);
  });

  /// The server's own service, but it hardly waits before it tries again.
  Future<OrderNoticeService> quick() async {
    // The key is bound to the venue, so it has to be the same one.
    final rows = await pool.execute(
      'SELECT venue_id::text FROM integration_vault',
    );
    final push = PushService(
      PushRepository(pool),
      vault: IntegrationSettings.fromEnvironment({
        'REALM_MASTER_KEY': _masterKey,
      }).vault,
      venueId: () async => rows.single.single! as String,
      publicUrl: Uri.parse('https://example.com'),
      http: service.client(),
      retryAfter: const Duration(milliseconds: 300),
    );
    return OrderNoticeService(OrderNoticeRepository(pool), push);
  }

  /// Moves every order on, without the server that would send the news.
  Future<void> become(String status) async {
    await pool.execute("UPDATE orders SET status = '$status'");
    await pool.execute(
      "UPDATE order_notices SET news = '$status', news_at = now()",
    );
  }

  test('never says that an order is ready after it was cancelled', () async {
    final (:token, order: _) = await order();
    await start([token]);
    final notices = await quick();
    service.statuses.add(503);
    await become('ready');
    final first = notices.sendNews();
    for (var i = 0; service.messages.isEmpty; i++) {
      expect(i, lessThan(200), reason: 'waited too long');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await become('cancelled');
    await [first, notices.sendNews()].wait;
    expect(
      [for (final one in await heard()) (one! as Map)['status']],
      ['ready', 'cancelled'], // The first one was refused.
    );
  });

  test('tries again while the order is still ready', () async {
    final (:token, order: _) = await order();
    await start([token]);
    final notices = await quick();
    service.statuses.add(503);
    await become('ready');
    await notices.sendNews();
    expect(
      [for (final one in await heard()) (one! as Map)['status']],
      ['ready', 'ready'], // The first one was refused.
    );
  });

  test('a refresh keeps what the guest has not heard yet', () async {
    final (:token, order: _) = await order();
    await start([token]);
    await pool.execute(
      "UPDATE order_notices SET news = 'ready', news_at = now()",
    );
    await start([token], language: .it);
    await venue.database.orderNotices.sendNews();
    expect(await heard(atLeast: 1), hasLength(1));
  });

  test('news that is too old is not sent any more', () async {
    final (:token, order: _) = await order();
    await start([token]);
    await pool.execute(
      "UPDATE order_notices SET news = 'ready', "
      "news_at = now() - interval '61 minutes'",
    );
    await venue.database.orderNotices.sendNews();
    expect(await heard(), isEmpty);
    final left = await pool.execute('SELECT news FROM order_notices');
    expect(left.single.single, isNull);
  });

  test('forgets a browser that is gone, and goes on for the others', () async {
    final first = await order();
    final second = await order();
    final other = TestPushBrowser(endpoint: 'https://web.push.apple.com/b');
    await start([first.token], browser: other);
    await start([second.token]);
    service.statuses.add(410);
    await move(first.order, .ready);
    for (var i = 0; await waiting() > 1; i++) {
      expect(i, lessThan(200), reason: 'waited too long');
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    service.messages.clear();
    await move(second.order, .ready);
    expect(await heard(atLeast: 1), hasLength(1));
  });

  test('refuses addresses that are no push service', () async {
    final (:token, order: _) = await order();
    final result = await start([
      token,
    ], browser: TestPushBrowser(endpoint: 'https://localhost/'));
    expect(result.errorOrNull?.code, ApiErrorCode.validationFailed);
    expect(await waiting(), 0);
  });

  test('guests and staff have the same key, and lose it together', () async {
    final (:token, order: _) = await order();
    await start([token]);
    final key = await venue.guest.call(getOrderNoticeKey, _none);
    expect(key.valueOrNull?.publicKey, isNotNull);
    expect(key, await venue.waiter.call(getPushKey, _none));
    final repository = PushRepository(pool);
    final old = (await repository.senderKey())!;
    await repository.replaceSenderKey(old, old: old, isOther: false);
    expect(await waiting(), 1);
    await repository.replaceSenderKey(old, old: old, isOther: true);
    expect(await waiting(), 0);
  });

  test('is off without a master key', () async {
    final other = await openVenue(
      postgres,
      publicUrl: Uri.parse('https://example.com'),
    );
    final key = await other.guest.call(getOrderNoticeKey, _none);
    expect(key.valueOrNull, const PushKeyDto(null));
  });
}
