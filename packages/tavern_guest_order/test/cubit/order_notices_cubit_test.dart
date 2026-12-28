import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_push_device/tavern_push_device.dart';

import '../sample.dart';

const _on = OrderNoticesOn();
const _off = OrderNoticesOff();
const _hidden = OrderNoticesHidden();
const _refused = OrderNoticesOff(wasRefused: true);

void main() {
  late FakeGuestOrderRepository server;
  late FakePushDevice device;
  late OrderTokenStore tokens;
  late GuestLanguage language;
  late int told;
  late OrderNoticesCubit cubit;
  setUp(() {
    server = FakeGuestOrderRepository()..noticeKey = 'server-key';
    device = FakePushDevice();
    tokens = .inMemory();
    language = .en;
    told = 0;
    cubit = OrderNoticesCubit(
      server,
      tokens,
      device,
      language: () => language,
      onTold: () => told++,
    );
    addTearDown(cubit.close);
  });

  Future<OrderToken> place({bool isTakeaway = true}) async {
    final token = OrderToken.random();
    tokens.add(token);
    await server.place(
      PlaceOrderRequest(
        tableCode: isTakeaway ? null : code,
        pickupName: isTakeaway ? 'Eva' : null,
        token: token,
        items: [OrderItemRequest(itemId: 'Lager', quantity: 1)],
        note: null,
        expectedTotal: lager.price,
      ),
    );
    return token;
  }

  void move(OrderToken token, OrderStatus status) =>
      server.orders.update(token, (order) => order.withStatus(status));
  Future<void> follow() => cubit.follow([...server.orders.values]);

  test('is turned on and off by a tap', () async {
    final token = await place();
    await follow();
    expect((cubit.state, server.notices), (_off, null));
    await cubit.turnOn();
    expect((cubit.state, told), (_on, 1));
    expect(server.notices!.tokens, [token]);
    expect(server.notices!.browser, FakePushDevice.sample);
    await follow();
    expect((cubit.state, told), (_on, 1)); // Nothing new to tell.
    await cubit.turnOff();
    expect((cubit.state, server.notices), (_off, null));
    expect(device.subscription, isNull);
    await follow();
    expect((cubit.state, server.notices), (_off, null));
  });

  test('is only for takeaway orders that are not ready', () async {
    await place(isTakeaway: false);
    server.noticeErrors.add(offline);
    await follow();
    expect(cubit.state, _hidden);
    expect(server.noticeErrors, hasLength(1)); // It did not even ask.
    server.noticeErrors.clear();
    final token = await place();
    for (final (status, state) in <(OrderStatus, OrderNotices)>[
      (.placed, _off),
      (.accepted, _off),
      (.ready, _hidden),
      (.served, _hidden),
    ]) {
      move(token, status);
      await follow();
      expect(cubit.state, state, reason: status.name);
    }
  });

  test('tells the server about later orders, and after a reload', () async {
    device.subscription = FakePushDevice.sample;
    final first = await place();
    await follow();
    expect(cubit.state, _on);
    expect(server.notices!.tokens, [first]);
    final second = await place();
    await follow();
    expect(cubit.state, _on);
    expect(server.notices!.tokens, [first, second]);
    expect(told, 2);
  });

  test('tells the server about another language', () async {
    device.subscription = FakePushDevice.sample;
    await place();
    await follow();
    language = .hr;
    await follow();
    expect(server.notices!.language, GuestLanguage.hr);
  });

  test('does not promise anything before the server knows', () async {
    await place();
    await follow();
    server.noticeErrors.add(offline);
    await cubit.turnOn();
    expect((cubit.state, told), (const OrderNoticesUnsure(), 0));
    server.noticeErrors.add(offline);
    await follow();
    expect(cubit.state, const OrderNoticesUnsure());
    await follow();
    expect((cubit.state, told), (_on, 1));

    // An order that the server does not know of yet takes the promise back.
    await place();
    server.noticeErrors.add(offline);
    await follow();
    expect(cubit.state, const OrderNoticesUnsure());
    await cubit.turnOff();
    expect((cubit.state, server.notices), (_off, null));
  });

  test('asks for the key again after an error', () async {
    await place();
    server.noticeErrors.add(offline);
    await follow();
    expect(cubit.state, _hidden);
    await follow();
    expect(cubit.state, _off);
  });

  test('offers nothing if the server sends none', () async {
    server.noticeKey = null;
    await place();
    await follow();
    expect(cubit.state, _hidden);
  });

  test('says why it cannot work', () async {
    await place();
    for (final support in PushSupport.values.where((s) => s != .ready)) {
      device.support = support;
      await follow();
      expect(cubit.state, OrderNoticesUnsupported(support));
    }
  });

  test('says that the browser refused, until the next tap', () async {
    await place();
    await follow();
    device.isBroken = true;
    await cubit.turnOn();
    expect(cubit.state, _refused);
    await follow();
    expect(cubit.state, _refused);
    device.isBroken = false;
    await cubit.turnOn();
    expect(cubit.state, _on);
  });

  test('gives up on a browser that the server cannot reach', () async {
    await place();
    await follow();
    server.noticeErrors.add(ApiError(code: .validationFailed, message: 'No.'));
    await cubit.turnOn();
    expect((cubit.state, device.subscription), (_refused, null));
  });

  test('an answer that comes after the guest turned it off', () async {
    await place();
    await follow();
    server.noticeErrors.add(offline);
    await cubit.turnOn();
    final answer = Completer<void>();
    server.delay = answer.future;
    final telling = follow(); // It tries again.
    final stopping = cubit.turnOff();
    expect(cubit.state, const OrderNoticesChanging(isTurningOn: false));
    answer.complete();
    await [telling, stopping].wait;
    expect((cubit.state, device.subscription), (_off, null));
    expect(told, 0);
  });

  test('takes the promise back while it tells of a new order', () async {
    device.subscription = FakePushDevice.sample;
    await place();
    await follow();
    expect(cubit.state, _on);
    await place();
    final answer = Completer<void>();
    server.delay = answer.future;
    final telling = follow();
    expect(cubit.state, const OrderNoticesChanging(isTurningOn: true));
    answer.complete();
    await telling;
    expect(cubit.state, _on);
  });

  test('also while it tells of something else', () async {
    device.subscription = FakePushDevice.sample;
    await place();
    await follow();
    language = .de;
    final answer = Completer<void>();
    server.delay = answer.future;
    final telling = follow();
    expect(cubit.state, _on); // Only the language is old.
    server.delay = null;
    await place();
    await follow();
    expect(cubit.state, const OrderNoticesChanging(isTurningOn: true));
    answer.complete();
    await telling;
    expect(cubit.state, _on);
  });

  for (final error in [
    offline,
    ApiError(code: .validationFailed, message: 'No.'),
  ]) {
    test('stays away if the order is over before ${error.code}', () async {
      device.subscription = FakePushDevice.sample;
      final token = await place();
      await follow();
      language = .de;
      server.noticeErrors.add(error);
      final answer = Completer<void>();
      server.delay = answer.future;
      final telling = follow();
      move(token, .served);
      await follow();
      answer.complete();
      await telling;
      expect(cubit.state, _hidden);
    });
  }

  test('stays away if the order is over before the guest answers', () async {
    final token = await place();
    await follow();
    device.isBroken = true;
    final turning = cubit.turnOn();
    move(token, .cancelled);
    await follow();
    await turning;
    expect(cubit.state, _hidden);
  });

  test('an order that comes while the server is told of another', () async {
    device.subscription = FakePushDevice.sample;
    await place();
    final answer = Completer<void>();
    server.delay = answer.future;
    final telling = follow();
    await pumpEventQueue();
    server.delay = null;
    await place();
    await follow();
    answer.complete();
    await telling;
    expect(server.notices!.tokens, hasLength(2));
    expect(cubit.state, _on);
  });

  test('late answers after closing are harmless', () async {
    await place();
    final answer = Completer<void>();
    server.delay = answer.future;
    final asking = follow();
    await cubit.close();
    answer.complete();
    await asking;
    await follow();
    await cubit.turnOn();
    await cubit.turnOff();
  });
}
