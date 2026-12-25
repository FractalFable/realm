import 'dart:convert';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

const _none = EmptyPayload();

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test('all staff see the same code, and can change it', () async {
    final venue = await openVenue(postgres, venueCode: true);
    final results = await Future.wait([
      for (var i = 0; i < 4; i++) ...[
        venue.boss.call(getVenueCode, _none),
        venue.waiter.call(getVenueCode, _none),
      ],
    ]);
    final first = results.first.valueOrNull!;
    expect(results.map((r) => r.valueOrNull), everyElement(first));

    final renewed = await venue.waiter.call(renewVenueCode, _none);
    final second = renewed.valueOrNull!;
    expect(second.code, isNot(first.code));
    expect(second.changedAt.isBefore(first.changedAt), isFalse);
    final seen = await venue.boss.call(getVenueCode, _none);
    expect(seen.valueOrNull, second);
  });

  test('the other screens hear about a new code', () async {
    final venue = await openVenue(postgres, venueCode: true);
    final socket = await venue.boss.listen();
    final types = socket
        .map((text) => (jsonDecode(text as String) as Map)['type'])
        .where((type) => type != LiveEvent.heartbeat)
        .first;
    await venue.waiter.call(renewVenueCode, _none);
    expect(await types, venueCodeChangedEvent);
    await socket.close();
  });

  test('guests cannot ask for it', () async {
    final venue = await openVenue(postgres, venueCode: true);
    for (final endpoint in [getVenueCode, renewVenueCode]) {
      final result = await venue.guest.call(endpoint, _none);
      expect(result.errorOrNull?.code, ApiErrorCode.unauthorized);
    }
  });

  group('an order to a table', () {
    late OpenVenue venue;
    late TableCode table;
    late MenuItemDto item;
    late VenueCode code;
    Future<VenueCode> read() async =>
        (await venue.waiter.call(getVenueCode, _none)).valueOrNull!.code;
    setUp(() async {
      venue = await openVenue(postgres, venueCode: true);
      await venue.boss.call(
        saveTable,
        const SaveTableRequest(id: null, name: '12', zone: null),
      );
      final tables = await venue.boss.call(getTables, _none);
      table = tables.valueOrNull!.tables.single.code;
      final menu = (await venue.guest.call(getMenu, _none)).valueOrNull!;
      item = menu.categories
          .expand((category) => category.items)
          .firstWhere((item) => item.isAvailable);
    });

    PlaceOrderRequest request(
      VenueCode? code, {
      TableCode? to,
      String? pickupName,
    }) => PlaceOrderRequest(
      tableCode: pickupName == null ? to ?? table : null,
      pickupName: pickupName,
      venueCode: code,
      token: .random(),
      items: [OrderItemRequest(itemId: item.id, quantity: 1)],
      note: null,
      expectedTotal: item.price,
    );
    Future<ApiResult<OrderDto>> place(PlaceOrderRequest body) =>
        venue.guest.call(placeOrder, body);
    void expectRefusal(ApiResult<void> result, String why) {
      expect(result.errorOrNull?.code, ApiErrorCode.forbidden);
      expect(result.errorOrNull?.fieldErrors, {'venueCode': why});
    }

    test('needs the code that is there now', () async {
      // Before staff have ever looked, no code is right.
      expectRefusal(await place(request(.random())), 'wrong');
      code = await read();
      expectRefusal(await place(request(null)), 'missing');
      expectRefusal(await place(request(.random(other: code))), 'wrong');
      final open = await venue.waiter.call(getOpenOrders, _none);
      expect(open.valueOrNull!.orders, isEmpty);

      final body = request(code);
      final order = (await place(body)).valueOrNull!;
      await venue.waiter.call(renewVenueCode, _none);
      expectRefusal(await place(request(code)), 'wrong');
      // It arrived with the old code, so sending it again is no new order.
      expect((await place(body)).valueOrNull, order);
      expect((await place(request(await read()))).isOk, isTrue);
    });

    test('is refused after too many wrong codes, even a right one', () async {
      await venue.boss.call(
        saveTable,
        const SaveTableRequest(id: null, name: '13', zone: null),
      );
      code = await read();
      final body = request(code);
      final order = (await place(body)).valueOrNull;
      for (var i = 0; i < 10; i++) {
        expectRefusal(await place(request(.random(other: code))), 'wrong');
      }
      expectRefusal(await place(request(code)), 'blocked');
      expect((await place(body)).valueOrNull, order);
      final tables = await venue.boss.call(getTables, _none);
      final other = tables.valueOrNull!.tables.last.code;
      expect((await place(request(code, to: other))).isOk, isTrue);
    });

    test('a guest who collects the order needs none', () async {
      expect((await place(request(null, pickupName: 'Eva'))).isOk, isTrue);
    });
  });

  test('is only there if the venue wants it', () async {
    final venue = await openVenue(postgres);
    expect((await venue.boss.download(getVenueCode.path)).status, 404);
  });
}
