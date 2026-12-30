import 'dart:async';

import 'package:postgres/postgres.dart' show ServerException;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'fake_messages.dart';
import 'open_venue.dart';

const _none = EmptyPayload();

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late FakeMessages services;
  late OpenVenue venue;
  // The venue's own server has a clock of its own. After a try that failed, it
  // looks at once whether anything else is due, and would send the message
  // itself if a test had just moved its clock.
  late DateTime venueNow;
  late DateTime now; // For the servers of [another].
  final evening = DateTime.utc(2026, 6, 19, 19, 30);

  Future<void> open({bool email = true, bool sms = true}) async {
    now = venueNow = DateTime.utc(2026, 6, 17, 11);
    services = await FakeMessages.start();
    addTearDown(services.close);
    venue = await openVenue(
      postgres,
      clock: () => venueNow,
      publicUrl: Uri.parse('https://example.com'),
      environment: {
        if (email) 'EMAIL_API_KEY': FakeMessages.emailKey,
        if (sms) 'SMS_API_KEY': FakeMessages.smsKey,
      },
      messages: services.address,
    );
  }

  Future<ReservationService> another({Uri? standIn}) async {
    final service = await venue.database.reservations(
      'Europe/London',
      clock: () => now,
      messagesStandIn: standIn ?? services.address,
    );
    addTearDown(service.close);
    return service;
  }

  Future<OrderToken> ask({
    String? email = 'guest@example.com',
    GuestLanguage? language = .en,
  }) async {
    final token = OrderToken.random();
    final asked = await venue.guest.call(
      requestReservation,
      RequestReservationRequest(
        token: token,
        at: evening,
        guests: 4,
        name: 'Ana Example',
        phone: '031555010',
        note: 'By the window',
        email: email,
        language: language,
      ),
    );
    expect(asked.isOk, isTrue);
    return token;
  }

  Future<ReservationDto> only() async => (await venue.waiter.call(
    getReservations,
    _none,
  )).valueOrNull!.reservations.single;
  Future<void> answer(ReservationStatus status, {String? tableId}) async {
    final result = await venue.waiter.call(
      answerReservation,
      AnswerReservationRequest(
        id: (await only()).id,
        status: status,
        tableId: tableId,
      ),
    );
    expect(result.isOk, isTrue);
  }

  // The service has refused it, and the server has noted that. Staff see a
  // message that is just going out as waiting too, so this asks the database.
  Future<void> isPostponed({int left = 0}) async {
    final pool = openDatabase(venue.databaseUrl);
    await _until(() async {
      final [[state]] = await pool.execute(
        'SELECT message_state FROM reservations',
      );
      return state == 'waiting' && services.statuses.length == left;
    });
    await pool.close();
  }

  // The server sends it after it has answered the staff.
  Future<void> becomes(MessageState? state) async {
    for (var i = 0; (await only()).message?.state != state; i++) {
      expect(i, lessThan(200), reason: 'It is ${(await only()).message}.');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('a guest with an email address gets an email', () async {
    await open();
    await ask(language: .sl);
    expect((await only()).email, 'guest@example.com');
    expect((await only()).message, isNull);
    await answer(.accepted);
    await becomes(.sent);
    expect((await only()).message?.channel, MessageChannel.email);
    final email = services.sent.single;
    expect(email.path, '/api.resend.com/emails');
    expect(email.body['to'], ['guest@example.com']);
    expect(email.body['subject'], 'Example Venue: vaša miza je rezervirana');
    final text = email.body['text']! as String;
    expect(text, contains('pet. 19. 6., 19:30\n4 osebe'));
    expect(text, contains('https://example.com'));
    // Anybody can enter another person's address.
    expect(text, isNot(contains('Ana')));
    expect(text, isNot(contains('window')));
  });

  test('others get a text message', () async {
    await open();
    await ask(email: null, language: null);
    await answer(.declined);
    await becomes(.sent);
    expect((await only()).message?.channel, MessageChannel.sms);
    final message = services.sent.single;
    expect(message.path, '/api.brevo.com/v3/transactionalSMS/send');
    expect(message.body['recipient'], '+38631555010');
    expect(
      message.body['content'],
      'Example Venue: sorry, we have no table for you: '
      'Fri 19 June, 19:30, 4 people.',
    );
  });

  test('guests know how they can get an answer', () async {
    Future<Set<MessageChannel>> channels() async => (await venue.guest.call(
      getReservationTimes,
      _none,
    )).valueOrNull!.channels;
    await open();
    expect(await channels(), MessageChannel.values.toSet());
    await open(email: false, sms: false);
    expect(await channels(), isEmpty);
    await ask();
    await answer(.accepted);
    expect((await only()).message, isNull);
  });

  test('a guest with an address gets a text if there are no emails', () async {
    await open(email: false);
    await ask();
    await answer(.accepted);
    await becomes(.sent);
    expect((await only()).message?.channel, MessageChannel.sms);
  });

  test('only news is worth a message', () async {
    await open();
    final table = await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '12', zone: null),
    );
    expect(table.isOk, isTrue);
    final id = (await venue.waiter.call(
      getReservations,
      _none,
    )).valueOrNull!.tables.single.id;
    await ask();
    await answer(.accepted);
    await becomes(.sent);
    await answer(.accepted, tableId: id);
    expect((await only()).message?.state, MessageState.sent);
    await answer(.arrived, tableId: id);
    expect((await only()).message, isNull);
    await answer(.accepted, tableId: id); // They were not here after all.
    expect((await only()).message, isNull);
    await answer(.declined);
    await becomes(.sent);
    expect(services.sent, hasLength(2));

    venueNow = DateTime.utc(2026, 6, 19, 19); // 20:00 there, so it is too late.
    await answer(.accepted);
    expect((await only()).message, isNull);
    expect(services.sent, hasLength(2));
  });

  test('tries again later, but not for ever', () async {
    await open();
    await ask();
    services.statuses.addAll([429, 429]);
    final service = await another();
    await answer(.accepted);
    await isPostponed(left: 1);
    await service.sendMessages(); // Too early.
    expect(services.statuses, hasLength(1));
    now = now.add(ReservationRepository.messageRetryAfter);
    await service.sendMessages();
    expect(services.statuses, isEmpty);
    expect((await only()).message?.state, MessageState.waiting);
    now = now.add(ReservationRepository.messageRetryAfter);
    await service.sendMessages();
    expect((await only()).message?.state, MessageState.sent);
    expect(services.sent, hasLength(1));

    services.statuses.addAll(List.filled(9, 429));
    await answer(.declined);
    await isPostponed(left: 8);
    for (var i = 0; i < 9; i++) {
      now = now.add(ReservationRepository.messageRetryAfter);
      await service.sendMessages();
    }
    expect((await only()).message?.state, MessageState.failed);
    expect(services.statuses, hasLength(9 - ReservationMessenger.maxTries));
  });

  test('a refusal is final, and admins see it', () async {
    await open();
    await ask();
    services.statuses.add(401);
    await answer(.accepted);
    await becomes(.failed);
    final health = (await venue.boss.call(getServerHealth, _none)).valueOrNull!;
    ServiceHealthDto of(OutsideService service) =>
        health.services.singleWhere((one) => one.service == service);
    expect(of(.email).problem, ServiceProblem.key);
    expect(of(.sms), ServiceHealthDto(service: .sms, isOn: true));
  });

  test('sends each message once, also with two servers', () async {
    await open();
    await ask();
    final two = [await another(), await another()];
    await answer(.accepted);
    await Future.wait([
      for (final service in two)
        for (var i = 0; i < 3; i++) service.sendMessages(),
    ]);
    await becomes(.sent);
    expect(services.sent, hasLength(1));
  });

  test('two quick answers arrive in order, and only the last counts', () async {
    await open();
    await ask();
    final isAsked = Completer<void>();
    final gate = Completer<void>();
    services.onNext = () {
      isAsked.complete();
      return gate.future;
    };
    await answer(.accepted);
    await isAsked.future;
    await answer(.declined);
    expect((await only()).message?.state, MessageState.waiting);
    gate.complete();
    await becomes(.sent);
    expect(
      [for (final one in services.sent) one.body['subject']],
      [
        'Example Venue: your table is reserved',
        'Example Venue: sorry, we have no table for you',
      ],
    );
  });

  test('a guest who cancels hears no more', () async {
    await open();
    final token = await ask();
    services.statuses.add(429);
    await answer(.accepted);
    await isPostponed();
    await venue.guest.call(cancelReservation, CancelReservationRequest(token));
    expect((await only()).message, isNull);
    now = now.add(ReservationRepository.messageRetryAfter);
    await (await another()).sendMessages();
    expect(services.sent, isEmpty);
  });

  test('a message that waited too long is not sent', () async {
    await open();
    await ask();
    services.statuses.add(429);
    await answer(.accepted);
    await isPostponed();
    now = DateTime.utc(2026, 6, 19, 19);
    await (await another()).sendMessages();
    expect((await only()).message?.state, MessageState.failed);
    expect(services.sent, isEmpty);
  });

  test('a server that stops while it sends does not send again', () async {
    await open();
    await ask();
    services.statuses.add(429);
    await answer(.accepted);
    await isPostponed();
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    final service = await another();
    await pool.execute("UPDATE reservations SET message_state = 'sending'");
    await service.sendMessages();
    expect((await only()).message?.state, MessageState.waiting);
    now = now.add(ReservationRepository.messageRetryAfter);
    await service.sendMessages();
    expect((await only()).message?.state, MessageState.failed);
    expect(services.sent, isEmpty);
  });

  test(
    'a database that fails before a message goes out costs no try',
    () async {
      await open();
      await ask();
      services.statuses.add(429);
      await answer(.accepted);
      await isPostponed();
      final service = await another();
      await service.sendMessages();
      final pool = openDatabase(venue.databaseUrl);
      addTearDown(pool.close);
      now = now.add(ReservationRepository.messageRetryAfter);
      await pool.execute('ALTER TABLE venue RENAME TO elsewhere');
      await service.sendMessages();
      expect(services.sent, isEmpty);
      await pool.execute('ALTER TABLE elsewhere RENAME TO venue');
      await service.sendMessages();
      expect((await only()).message?.state, MessageState.sent);
      expect(services.sent, hasLength(1));
    },
  );

  test('a server that is closed sends nothing more', () async {
    await open();
    await ask();
    services.statuses.add(429);
    await answer(.accepted);
    await isPostponed();
    now = now.add(ReservationRepository.messageRetryAfter);
    final service = await another();
    await service.close();
    await service.sendMessages();
    expect((await only()).message?.state, MessageState.waiting);
    expect(services.sent, isEmpty);
  });

  test('a language that the server does not know becomes English', () async {
    await open();
    await ask(language: null);
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    await pool.execute("UPDATE reservations SET language = 'fr'");
    await answer(.accepted);
    await becomes(.sent);
    expect(
      services.sent.single.body['subject'],
      'Example Venue: your table is reserved',
    );
  });

  test('bad rows are refused', () async {
    await open();
    await ask(email: null);
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    const id = 'message_id = gen_random_uuid()';
    for (final change in [
      "email = 'nobody'",
      "language = 'English'",
      id,
      "$id, message_channel = 'sms', message_state = 'waiting'",
      "$id, message_channel = 'email', message_state = 'sent'",
      "$id, message_channel = 'pigeon', message_state = 'sent'",
      "$id, message_channel = 'sms', message_state = 'lost'",
      '''
$id, message_channel = 'sms', message_state = 'sent', message_due_at = now()''',
    ]) {
      await expectLater(
        pool.execute('UPDATE reservations SET $change'),
        throwsA(isA<ServerException>().having((e) => e.code, 'code', '23514')),
        reason: change,
      );
    }
    await pool.execute(
      "UPDATE reservations SET $id, message_channel = 'sms', "
      "message_state = 'waiting', message_due_at = now()",
    );
  });

  test('every language has every text', () {
    for (final language in GuestLanguage.values) {
      for (final status in <ReservationStatus>[.accepted, .declined]) {
        final reservation = (at: evening, guests: 20, status: status);
        final email = reservationEmail(
          reservation,
          venueName: 'Example Venue',
          language: language,
          website: null,
        );
        expect(email.text, contains(language.reservationMoment(evening)));
        expect(email.text, isNot(contains('null')));
        // One message, which is what the venue pays for.
        final text = cheapSms(
          reservationSms(
            reservation,
            venueName: 'Example Venue with a Long Name',
            language: language,
          ),
        );
        expect(text.length, lessThanOrEqualTo(160), reason: text);
        expect(isPlainSms(text), isTrue, reason: text);
      }
    }
  });
}

Future<void> _until(Future<bool> Function() isDone) async {
  for (var i = 0; !await isDone(); i++) {
    expect(i, lessThan(200));
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
