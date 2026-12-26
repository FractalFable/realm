import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:realm_web_push/realm_web_push.dart' show PushOutcome;
import 'package:realm_web_push/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'open_venue.dart';

const _none = EmptyPayload();
const _table = GuestTableDto(name: '12', zone: 'Terrace');
final _oldKey = base64.encode(List.generate(32, (i) => i));
final _newKey = base64.encode(List.generate(32, (i) => i + 1));

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late TestPushService service;
  late TestPushBrowser phone;
  setUp(() async {
    service = await TestPushService.start();
    addTearDown(service.stop);
    phone = TestPushBrowser();
  });

  Future<OpenVenue> open({
    bool hasMasterKey = true,
    String? address = 'https://example.com',
  }) => openVenue(
    postgres,
    environment: {if (hasMasterKey) 'REALM_MASTER_KEY': _oldKey},
    publicUrl: address == null ? null : Uri.parse(address),
    http: service.client(),
  );
  Future<ApiResult<void>> subscribe(Browser browser, [TestPushBrowser? push]) {
    final TestPushBrowser(:endpoint, :p256dh, :auth) = push ?? phone;
    return browser.call(
      subscribeToPush,
      PushSubscriptionDto(endpoint: endpoint, p256dh: p256dh, auth: auth),
    );
  }

  /// Notifies, and returns which browsers heard of it.
  Future<List<String>> notified(OpenVenue venue) async {
    service.messages.clear();
    await venue.database.push.notify(.order, table: _table);
    return [for (final message in service.messages) message.endpoint];
  }

  Future<void> sql(OpenVenue venue, String statement) async {
    final pool = openDatabase(venue.databaseUrl);
    await pool.execute(statement);
    await pool.close();
  }

  Future<void> until(bool Function() isTrue) async {
    for (var i = 0; !isTrue(); i++) {
      expect(i, lessThan(200), reason: 'waited too long');
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  test('new orders and calls reach the phone once, encrypted', () async {
    final venue = await open();
    expect((await subscribe(venue.waiter)).isOk, isTrue);
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '12', zone: 'Terrace'),
    );
    final tables = await venue.boss.call(getTables, _none);
    final code = tables.valueOrNull!.tables.single.code;
    final menu = (await venue.guest.call(getMenu, _none)).valueOrNull!;
    final item = menu.categories.first.items.firstWhere((i) => i.isAvailable);
    final order = PlaceOrderRequest(
      tableCode: code,
      token: .random(),
      items: [OrderItemRequest(itemId: item.id, quantity: 1)],
      note: 'A secret',
      expectedTotal: item.price,
    );
    for (var tries = 0; tries < 2; tries++) {
      expect((await venue.guest.call(placeOrder, order)).isOk, isTrue);
    }
    final takeaway = PlaceOrderRequest(
      pickupName: 'Eva',
      token: .random(),
      items: order.items,
      note: null,
      expectedTotal: item.price,
    );
    expect((await venue.guest.call(placeOrder, takeaway)).isOk, isTrue);
    for (final kind in [...TableCallKind.values, TableCallKind.bill]) {
      final request = CallStaffRequest(tableCode: code, kind: kind);
      expect((await venue.guest.call(callStaff, request)).isOk, isTrue);
    }
    await until(() => service.messages.length >= 4);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(
      [for (final (endpoint: _, :body) in service.messages) phone.decrypt(body)]
          .map(jsonDecode),
      unorderedEquals([
        for (final notice in ['order', 'waiter', 'bill'])
          {'notice': notice, 'table': '12', 'zone': 'Terrace'},
        {'notice': 'takeaway'},
      ]),
    );
  });

  test(
    'says once that a guest wants a table, and nothing about them',
    () async {
      final venue = await open();
      await subscribe(venue.waiter);
      final times = await venue.guest.call(getReservationTimes, _none);
      final day = times.valueOrNull!.days.last;
      final request = RequestReservationRequest(
        token: .random(),
        at: day.date.add(Duration(minutes: day.times.first)),
        guests: 4,
        name: 'Eva',
        phone: '+15550100123',
      );
      for (var tries = 0; tries < 2; tries++) {
        expect(
          (await venue.guest.call(requestReservation, request)).isOk,
          isTrue,
        );
      }
      await venue.guest.call(
        cancelReservation,
        CancelReservationRequest(request.token),
      );
      await until(() => service.messages.isNotEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final (endpoint: _, :body) = service.messages.single;
      expect(jsonDecode(phone.decrypt(body)), {'notice': 'reservation'});
    },
  );

  test('an order that staff take reaches everybody else', () async {
    final venue = await open();
    final other = TestPushBrowser();
    await subscribe(venue.waiter);
    await subscribe(venue.boss, other);
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '12', zone: null),
    );
    final tables = await venue.boss.call(getTables, _none);
    final menu = (await venue.guest.call(getMenu, _none)).valueOrNull!;
    final item = menu.categories.first.items.firstWhere((i) => i.isAvailable);
    final taken = await venue.waiter.call(
      takeOrder,
      TakeOrderRequest(
        tableId: tables.valueOrNull!.tables.single.id,
        token: .random(),
        items: [OrderItemRequest(itemId: item.id, quantity: 1)],
        note: null,
        expectedTotal: item.price,
      ),
    );
    expect(taken.isOk, isTrue);
    await until(() => service.messages.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(service.messages.single.endpoint, other.endpoint);
  });

  test("says once which checklists are late, by the venue's clock", () async {
    final venue = await open();
    await subscribe(venue.waiter);
    final now = DateTime.now().toUtc();
    final today = DateTime.utc(now.year, now.month, now.day);
    Future<void> add(String name) => venue.boss.call(
      saveChecklist,
      SaveChecklistRequest(
        id: null,
        name: name,
        tasks: const ['Lights', 'Till'],
        schedule: ChecklistSchedule(
          days: Weekday.values.toSet(),
          hours: .parse(opens: '00:00', closes: '00:00'),
          everyMinutes: null,
        ),
      ),
    );
    for (final name in ['Bar', 'Done', 'Kitchen']) {
      await add(name);
    }
    final lists = (await venue.database.checklists.load()).checklists;
    for (final (name, task) in [
      ('Done', 'Lights'),
      ('Done', 'Till'),
      ('Kitchen', 'Till'),
    ]) {
      final ticked = await venue.waiter.call(
        tickTask,
        TickTaskRequest(
          checklistId: lists.firstWhere((list) => list.name == name).id,
          day: today,
          startMinute: 0,
          task: task,
          isDone: true,
        ),
      );
      expect(ticked.isOk, isTrue);
    }
    // They were there all day, whatever time it is while this runs.
    await sql(
      venue,
      "UPDATE checklists SET changed_at = now() - interval '2 days'",
    );
    // The venue is two hours ahead.
    Future<void> look(Duration after) => venue.database.checklists.tellLate((
      moment: today.add(after - const Duration(hours: 2)),
      local: today.add(after),
    ));
    await look(const Duration(hours: 23, minutes: 59));
    await look(const Duration(hours: 26)); // Too late to say.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(service.messages, isEmpty);

    // Two servers can look at the same time.
    await [
      look(const Duration(hours: 24)),
      look(const Duration(hours: 24)),
    ].wait;
    await look(const Duration(hours: 24, minutes: 1));
    await until(() => service.messages.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final said = [
      for (final (endpoint: _, :body) in service.messages)
        jsonDecode(phone.decrypt(body)) as Map,
    ];
    expect({for (final one in said) one['notice']}, {'checklist'});
    final names = [
      for (final one in said) ...(one['checklists'] as String).split(', '),
    ];
    expect(names..sort(), ['Bar', 'Kitchen']);

    // One that is new or changed only since then was not there to be done.
    await sql(venue, 'DELETE FROM checklist_notices');
    await sql(
      venue,
      "UPDATE checklists SET changed_at = now() + interval '2 days'",
    );
    service.messages.clear();
    await look(const Duration(hours: 24));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(service.messages, isEmpty);
  });

  test('says nothing about who collects an order', () async {
    final venue = await open();
    await subscribe(venue.waiter);
    await venue.database.push.notify(
      .takeaway,
      table: const GuestTableDto(name: 'Eva', zone: null, isTakeaway: true),
    );
    final (endpoint: _, :body) = service.messages.single;
    expect(jsonDecode(phone.decrypt(body)), {'notice': 'takeaway'});
  });

  test(
    'goes on while nobody uses the app, and ends with the session',
    () async {
      final venue = await open();
      await subscribe(venue.waiter);
      expect(await notified(venue), [phone.endpoint]);

      await sql(
        venue,
        "UPDATE sessions SET last_used_at = last_used_at - interval '3 hours'",
      );
      expect((await venue.waiter.call(getPushKey, _none)).isOk, isFalse);
      expect(await notified(venue), [phone.endpoint]);

      await sql(
        venue,
        "UPDATE sessions SET created_at = created_at - interval '13 hours', "
        "expires_at = expires_at - interval '12 hours 1 second'",
      );
      expect(await notified(venue), isEmpty);
    },
  );

  test('ends when the person signs out or turns it off', () async {
    final venue = await open();
    await subscribe(venue.waiter);
    await venue.waiter.call(unsubscribeFromPush, _none);
    expect(await notified(venue), isEmpty);
    await subscribe(venue.waiter);
    await venue.waiter.call(signOut, _none);
    expect(await notified(venue), isEmpty);
    expect(
      (await subscribe(venue.waiter)).errorOrNull?.code,
      ApiErrorCode.unauthorized,
    );
  });

  test('ends when an admin locks the person out', () async {
    final venue = await open();
    await subscribe(venue.waiter);
    final staff = (await venue.boss.call(getStaff, _none)).valueOrNull!;
    final ana = staff.members.firstWhere((m) => m.displayName == 'Ana');
    final changed = await venue.boss.call(
      updateStaff,
      UpdateStaffRequest.setDisabled(ana.accountId, isDisabled: true),
    );
    expect(changed.isOk, isTrue);
    expect(await notified(venue), isEmpty);
  });

  test('a shared tablet hears everything once', () async {
    final venue = await open();
    await subscribe(venue.waiter);
    await subscribe(venue.waiter);
    await subscribe(venue.boss); // The same browser, whose cookies were lost.
    expect(await notified(venue), [phone.endpoint]);
    final other = TestPushBrowser(endpoint: 'https://web.push.apple.com/b');
    await subscribe(venue.waiter, other);
    expect(
      await notified(venue),
      unorderedEquals([phone.endpoint, other.endpoint]),
    );
  });

  test(
    'forgets browsers that are gone, and tries again after errors',
    () async {
      final venue = await open();
      await subscribe(venue.waiter);
      // Like the server's own, but it hardly waits before it tries again.
      final pool = openDatabase(venue.databaseUrl);
      addTearDown(pool.close);
      const pause = Duration(milliseconds: 50);
      final outcomes = <(PushOutcome, DateTime)>[];
      final push = PushService(
        PushRepository(pool),
        vault: IntegrationSettings.fromEnvironment({
          'REALM_MASTER_KEY': _oldKey,
        }).vault,
        venueId: () async => 'v1',
        publicUrl: Uri.parse('https://example.com'),
        http: service.client(),
        retryAfter: pause,
        onOutcome: (outcome, _, sentAt) => outcomes.add((outcome, sentAt)),
      );
      await venue.database.push.key();
      await sql(venue, 'DELETE FROM push_sender_key');
      service.statuses.addAll([503]);
      final before = DateTime.now();
      await push.notify(.order, table: _table);
      expect(service.messages, hasLength(2));
      // Only the last try counts, and from when it went out.
      final (outcome, sentAt) = outcomes.single;
      expect(outcome, PushOutcome.sent);
      expect(sentAt.difference(before), greaterThanOrEqualTo(pause));
      service.statuses.addAll([410]);
      expect(await notified(venue), hasLength(1));
      expect(await notified(venue), isEmpty);
    },
  );

  test('one browser that fails stops no other', () async {
    final venue = await open();
    final other = TestPushBrowser(endpoint: 'https://web.push.apple.com/b');
    await subscribe(venue.waiter);
    await subscribe(venue.boss, other);
    await sql(venue, r'''
CREATE FUNCTION fail() RETURNS trigger LANGUAGE plpgsql AS
  $$ BEGIN RAISE EXCEPTION 'no'; END $$''');
    await sql(venue, '''
CREATE TRIGGER fail BEFORE DELETE ON push_subscriptions
  FOR EACH ROW EXECUTE FUNCTION fail()''');
    service.statuses.addAll([410, 410]);
    expect(await notified(venue), hasLength(2));
    expect(
      await notified(venue),
      unorderedEquals([phone.endpoint, other.endpoint]),
    );
  });

  test('refuses addresses that are no push service', () async {
    final venue = await open();
    for (final endpoint in [
      'https://localhost/',
      'http://web.push.apple.com/a',
    ]) {
      final result = await subscribe(
        venue.waiter,
        TestPushBrowser(endpoint: endpoint),
      );
      expect(result.errorOrNull?.code, ApiErrorCode.validationFailed);
    }
    expect(await notified(venue), isEmpty);
  });

  test('is only for staff', () async {
    final venue = await open();
    for (final result in [
      await venue.guest.call(getPushKey, _none),
      await subscribe(venue.guest),
      await venue.guest.call(unsubscribeFromPush, _none),
    ]) {
      expect(result.errorOrNull?.code, ApiErrorCode.unauthorized);
    }
  });

  test('is off without a master key or a secure address', () async {
    for (final venue in [
      await open(hasMasterKey: false),
      await open(address: null),
      await open(address: 'http://example.com'),
    ]) {
      final key = await venue.waiter.call(getPushKey, _none);
      expect(key.valueOrNull, const PushKeyDto(null));
      await subscribe(venue.waiter);
      expect(await notified(venue), isEmpty);
    }
  });

  test(
    'keeps its key when the master key changes, not when it is lost',
    () async {
      final venue = await open();
      await subscribe(venue.waiter);
      final first = await venue.database.push.key();
      expect(first.publicKey, isNotNull);
      Future<PushKeyDto> keyWith(String masterKeys) async {
        final database = (await TavernDatabase.open(
          {'DATABASE_URL': venue.databaseUrl, 'REALM_MASTER_KEY': masterKeys},
          defaultMigrations: Directory('migrations'),
          defaultAuthMigrations: Directory(
            '../../packages/realm_auth/migrations',
          ),
          publicUrl: Uri.parse('https://example.com'),
          http: service.client(),
        ))!;
        final key = await database.push.key();
        await database.close();
        return key;
      }

      expect(await keyWith('2:$_newKey,1:$_oldKey'), first);
      expect(await keyWith('2:$_newKey'), first);
      expect(await notified(venue), hasLength(1));
      expect(await keyWith('1:$_oldKey'), isNot(first));
      expect(await notified(venue), isEmpty);

      final pool = openDatabase(venue.databaseUrl);
      addTearDown(pool.close);
      final rows = await pool.execute('SELECT * FROM push_sender_key');
      expect(rows, hasLength(1));
      await expectLater(
        pool.execute(
          'INSERT INTO push_sender_key SELECT * FROM push_sender_key',
        ),
        throwsA(isA<ServerException>()),
      );
    },
  );
}
