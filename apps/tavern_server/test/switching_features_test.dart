import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'open_venue.dart';

const _none = EmptyPayload();

/// Everything that a venue can turn on and off.
const _all = VenueCapabilities(
  onlineOrderingEnabled: true,
  takeawayEnabled: true,
  venueCodeEnabled: true,
  songRequestsEnabled: true,
  itemOptionsEnabled: true,
  eventsEnabled: true,
  triviaEnabled: true,
  reservationsEnabled: true,
);

void main() {
  late TestPostgres postgres;
  late OpenVenue venue;
  late VenueCapabilities now;
  WeatherService? weather;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());
  setUp(() async {
    now = _all;
    weather = null;
    venue = await openVenue(
      postgres,
      capabilities: () => now,
      forecasting: () => weather,
    );
  });

  Future<VenueCapabilities> seen() async => (await venue.guest.call(
    getVenueBootstrap,
    _none,
  )).valueOrNull!.capabilities;

  /// The status of a `GET`, which the server sends in JSON.
  Future<int> status(Browser browser, String path) async =>
      (await browser.download(path)).status;

  test('what is off is gone at once, and comes back', () async {
    for (final (off, paths) in [
      (
        _all.copyWith(eventsEnabled: false),
        [getEvents.path, getAllEvents.path],
      ),
      (
        _all.copyWith(triviaEnabled: false),
        [getTriviaGame.path, getTriviaQuestions.path],
      ),
      (_all.copyWith(songRequestsEnabled: false), [getSongRequests.path]),
      (_all.copyWith(reservationsEnabled: false), [getReservationTimes.path]),
      (_all.copyWith(venueCodeEnabled: false), [getVenueCode.path]),
      (_all.copyWith(takeawayEnabled: false), [getTakeaway.path]),
      (_all.copyWith(onlineOrderingEnabled: false), [getTakeaway.path]),
    ]) {
      for (final path in paths) {
        now = _all;
        expect(await status(venue.boss, path), 200, reason: path);
        now = off;
        expect(await status(venue.boss, path), 404, reason: path);
      }
      now = _all;
      expect((await seen()).toJson(), _all.toJson());
    }
  });

  test(
    'reservations that are there go on while no new ones can come',
    () async {
      final day = (await venue.guest.call(
        getReservationTimes,
        _none,
      )).valueOrNull!.days.last;
      RequestReservationRequest wish() => RequestReservationRequest(
        token: .random(),
        at: day.date.add(Duration(minutes: day.times.first)),
        guests: 4,
        name: 'Ana Example',
        phone: '+15550100123',
      );
      final first = wish();
      await venue.guest.call(requestReservation, first);
      now = _all.copyWith(reservationsEnabled: false);
      final refused = await venue.guest.call(requestReservation, wish());
      expect(refused.errorOrNull?.code, ApiErrorCode.notFound);
      // The first one is there, whether or not its answer has arrived.
      expect((await venue.guest.call(requestReservation, first)).isOk, isTrue);

      final seen = await venue.waiter.call(getReservations, _none);
      final one = seen.valueOrNull!.reservations.single;
      final answered = await venue.waiter.call(
        answerReservation,
        AnswerReservationRequest(id: one.id, status: .accepted, tableId: null),
      );
      expect(answered.isOk, isTrue);
      final mine = await venue.guest.call(
        getMyReservations,
        MyReservationsRequest([first.token]),
      );
      expect(
        mine.valueOrNull!.reservations.single.status,
        ReservationStatus.accepted,
      );
      final cancelled = await venue.guest.call(
        cancelReservation,
        CancelReservationRequest(first.token),
      );
      expect(cancelled.isOk, isTrue);
    },
  );

  test('guests do not learn more while something is off', () async {
    now = const VenueCapabilities();
    final photo = await venue.guest.download(photoPath('1'));
    expect(photo.status, 404);
    expect(photo.headers.value('cache-control'), 'no-store');
    final questions = await venue.guest.call(getTriviaQuestions, _none);
    expect(questions.errorOrNull?.code, ApiErrorCode.notFound);
    expect(await seen(), const VenueCapabilities());
  });

  test('admins change options only while there are some', () async {
    const request = SetAvailabilityRequest(
      '00000000-0000-0000-0000-000000000000',
      isAvailable: false,
    );
    now = _all.copyWith(itemOptionsEnabled: false);
    final refused = await venue.boss.call(setMenuOptionAvailability, request);
    expect(refused.errorOrNull?.message, contains('turned this off'));
    // The rest of the menu is still there.
    expect((await venue.guest.call(getMenu, _none)).isOk, isTrue);
  });

  test('the forecast can come and go', () async {
    expect((await seen()).weatherEnabled, isFalse);
    expect(await status(venue.waiter, getWeather.path), 404);
    weather = WeatherService(_Drought());
    expect((await seen()).weatherEnabled, isTrue);
    expect(await status(venue.waiter, getWeather.path), 503);
    weather = null;
    expect((await seen()).weatherEnabled, isFalse);
  });

  group('an order', () {
    late TableCode table;
    late MenuItemDto item;
    setUp(() async {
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

    Future<ApiResult<OrderDto>> order({
      OrderToken? token,
      VenueCode? code,
      bool isTakeaway = false,
    }) => venue.guest.call(
      placeOrder,
      PlaceOrderRequest(
        tableCode: isTakeaway ? null : table,
        pickupName: isTakeaway ? 'Ana' : null,
        token: token ?? .random(),
        venueCode: code,
        items: [OrderItemRequest(itemId: item.id, quantity: 1)],
        note: null,
        expectedTotal: item.price,
      ),
    );

    test('follows the switches', () async {
      final locked = await order();
      expect(locked.errorOrNull?.fieldErrors, contains('venueCode'));
      now = _all.copyWith(venueCodeEnabled: false);
      expect((await order()).isOk, isTrue);
      now = now.copyWith(onlineOrderingEnabled: false);
      expect((await order()).errorOrNull?.fieldErrors, {'ordering': 'off'});
      // Staff still see what came before.
      final open = await venue.waiter.call(getOpenOrders, _none);
      expect(open.valueOrNull!.orders, hasLength(1));
    });

    test('that is already here is no longer refused', () async {
      final on = _all.copyWith(venueCodeEnabled: false);
      for (final (isTakeaway, off, field) in [
        (false, on.copyWith(onlineOrderingEnabled: false), 'ordering'),
        (true, on.copyWith(onlineOrderingEnabled: false), 'ordering'),
        (true, on.copyWith(takeawayEnabled: false), 'takeaway'),
      ]) {
        now = on;
        final token = OrderToken.random();
        final placed = await order(token: token, isTakeaway: isTakeaway);
        expect(placed.isOk, isTrue, reason: '${placed.errorOrNull}');
        now = off;
        // As when the answer got lost and the guest tries again.
        final again = await order(token: token, isTakeaway: isTakeaway);
        expect(again.valueOrNull?.id, placed.valueOrNull!.id);
        final other = await order(isTakeaway: isTakeaway);
        expect(other.errorOrNull?.code, ApiErrorCode.forbidden);
        expect(other.errorOrNull?.fieldErrors, {field: 'off'});
      }
    });

    test('with too many wrong codes stays blocked', () async {
      final right = (await venue.waiter.call(
        getVenueCode,
        _none,
      )).valueOrNull!.code;
      final wrong = VenueCode.random(other: right);
      for (var i = 0; i < 10; i++) {
        await order(code: wrong);
      }
      now = _all.copyWith(venueCodeEnabled: false);
      expect((await seen()).venueCodeEnabled, isFalse);
      now = _all;
      final blocked = await order(code: right);
      expect(blocked.errorOrNull?.fieldErrors, {'venueCode': 'blocked'});
    });
  });
}

/// A weather service without an answer.
class _Drought implements WeatherProvider {
  @override
  Future<WeatherReport> fetch({WeatherReport? last}) =>
      throw const WeatherException('dry');
}
