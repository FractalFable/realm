import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:realm_core/realm_core.dart' show IntegrationProvider;
import 'package:realm_llm/realm_llm.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:realm_web_push/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'fake_besteron.dart';
import 'open_venue.dart';

const _none = EmptyPayload();
final _masterKey = base64.encode(List.generate(32, (i) => i));
final _noon = DateTime.utc(2026, 6, 17, 12);

final _payment = PaymentOrder(
  id: '00000000-0000-4000-8000-000000000001',
  amount: Money(minorUnits: 100, currencyCode: 'EUR'),
  description: 'Example Venue',
  email: 'guest@example.com',
  languageCode: 'en',
  validFor: const Duration(minutes: 10),
  returnUrl: Uri.parse('https://example.com'),
  notificationUrl: Uri.parse('https://example.com'),
);

final class _FakeLlm implements LlmProvider {
  LlmProblem? problem;

  @override
  Future<LlmTurn> next(LlmRequest request) async => switch (problem) {
    null => const LlmTurn(text: 'Hello', calls: [], raw: ''),
    final problem => throw LlmException(problem, 'As the test wants.'),
  };
}

final class _FakeWeather implements WeatherProvider {
  @override
  Future<WeatherReport> fetch({WeatherReport? last}) async =>
      throw const WeatherException('Down.');
}

final class _FakeSender implements MessageSender {
  MessageException? problem;

  @override
  Future<void> send(OutgoingMessage message) async => switch (problem) {
    null => null,
    final problem => throw problem,
  };
}

final class _FakeTill implements PosFiscalProvider {
  FiscalException? problem;

  @override
  Future<void> confirm(String tillId) async => switch (problem) {
    null => null,
    final problem => throw problem,
  };

  @override
  Future<List<TillEntry>> articles() async =>
      throw const FiscalRefused('No such business.');

  @override
  Object? noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  group('a watch', () {
    late DateTime now;
    late ServiceWatch watch;
    setUp(() {
      now = _noon;
      watch = ServiceWatch(clock: () => now);
    });

    test('knows nothing at first', () {
      expect(watch.workedAt ?? watch.failedAt ?? watch.trouble, isNull);
    });

    test('remembers what the language model said', () async {
      final llm = _FakeLlm();
      final watched = WatchedLlm(llm, watch);
      const request = LlmRequest(instructions: '', messages: []);
      for (final (problem, expected) in <(LlmProblem, ServiceProblem)>[
        (.key, .key),
        (.cancelled, .key), // Says nothing about the service.
        (.request, .failed),
        (.limit, .limit),
        (.unavailable, .unavailable),
        (.unreachable, .unavailable),
        (.declined, .unavailable), // Says nothing, so the last one stays.
      ]) {
        llm.problem = problem;
        await expectLater(
          watched.next(request),
          throwsA(isA<LlmException>().having((e) => e.problem, '', problem)),
        );
        expect(watch.trouble?.problem, expected, reason: problem.name);
      }
      llm.problem = .key;
      await expectLater(watched.next(request), throwsA(isA<LlmException>()));
      final failedAt = now;
      now = now.add(const Duration(minutes: 1));
      llm.problem = null;
      expect((await watched.next(request)).text, 'Hello');
      expect(watch.workedAt, now);
      expect(watch.failedAt, failedAt);
      expect(watch.trouble, isNull);
    });

    test('remembers what the till said', () async {
      final till = _FakeTill();
      final watched = WatchedTill(till, watch);
      for (final (problem, expected) in <(FiscalException, ServiceProblem)>[
        (const FiscalUnavailable('Busy.'), .unavailable),
        (const FiscalAccessDenied('Not with secret-123.'), .key),
        (const FiscalUnclear(), .failed),
        // About one sale. It may not even have reached the till.
        (const FiscalRefused('No.'), .failed),
      ]) {
        till.problem = problem;
        await expectLater(watched.confirm('1'), throwsA(problem));
        // Without the till's own words, which could quote a credential.
        expect(watch.trouble, (problem: expected, detail: null));
      }
      watch.note(null);
      // But this is about the whole account.
      await expectLater(watched.articles(), throwsA(isA<FiscalRefused>()));
      expect(watch.trouble?.problem, ServiceProblem.failed);
    });

    test('an older call that takes longer changes nothing', () async {
      Future<void> late(Future<void> Function() end, String? problem) async {
        final watch = ServiceWatch(clock: () => now);
        final gate = Completer<void>();
        final asking = watch.follow<void, WeatherException>(() async {
          await gate.future;
          await end();
        }, (e) => (problem: .unavailable, detail: e.reason));
        final result = asking.then((_) => null, onError: (Object _) => null);
        now = now.add(const Duration(minutes: 1));
        watch.note(problem == null ? null : (problem: .key, detail: problem));
        gate.complete();
        await result;
        expect(watch.trouble?.detail, problem);
        expect(problem == null ? watch.workedAt : watch.failedAt, now);
      }

      await late(() async => throw const WeatherException('Down.'), null);
      await late(() async => throw const WeatherException('Down.'), 'New.');
      await late(() async {}, 'New.');
    });

    test('remembers how messages went, but not about one guest', () async {
      final sender = _FakeSender();
      final watched = WatchedMessages(sender, watch);
      const message = OutgoingMessage(
        id: '1',
        to: 'guest@example.com',
        fromName: '',
        subject: '',
        text: '',
      );
      await watched.send(message);
      expect(watch.workedAt, now);
      sender.problem = const MessageException(null, 'No such number.');
      await expectLater(watched.send(message), throwsA(sender.problem));
      expect(watch.trouble, isNull);
      sender.problem = const MessageException(.limit, 'No money left.');
      await expectLater(watched.send(message), throwsA(sender.problem));
      expect(watch.trouble, (
        problem: ServiceProblem.limit,
        detail: 'No money left.',
      ));
    });

    test('ignores a failure that is not about the service', () async {
      await expectLater(
        watch.follow<void, FiscalException>(
          () async => throw const FormatException(),
          (e) => (problem: .failed, detail: null),
        ),
        throwsFormatException,
      );
      expect(watch.failedAt, isNull);
    });
  });

  group('the server', () {
    late TestPostgres postgres;
    setUpAll(() async => postgres = await TestPostgres.start());
    tearDownAll(() => postgres.stop());

    Future<ServerHealthDto> check(OpenVenue venue) async =>
        (await venue.boss.call(getServerHealth, _none)).valueOrNull!;

    ServiceHealthDto of(ServerHealthDto health, OutsideService service) =>
        health.services.singleWhere((s) => s.service == service);

    test('tells only admins', () async {
      final venue = await openVenue(postgres);
      for (final (person, code) in [
        (venue.guest, ApiErrorCode.unauthorized),
        (venue.waiter, ApiErrorCode.forbidden),
      ]) {
        final refused = await person.call(getServerHealth, _none);
        expect(refused.errorOrNull?.code, code);
      }
    });

    test('measures the database, and knows what is off', () async {
      final before = DateTime.now().toUtc();
      final venue = await openVenue(postgres);
      final health = await check(venue);
      expect(health.startedAt.isBefore(before), isFalse);
      expect(health.checkedAt.isBefore(health.startedAt), isFalse);
      expect(health.databaseDelay, greaterThan(Duration.zero));
      expect(health.databaseBytes, greaterThan(1000000));
      expect(health.lastBackupAt, isNull);
      expect(health.services, [
        for (final service in OutsideService.values)
          ServiceHealthDto(service: service, isOn: false),
      ]);
      expect((await check(venue)).startedAt, health.startedAt);

      final pool = openDatabase(venue.databaseUrl);
      addTearDown(pool.close);
      await pool.execute(
        "INSERT INTO last_backup (made_at) VALUES ('2026-06-17T040000Z')",
      );
      expect((await check(venue)).lastBackupAt, DateTime.utc(2026, 6, 17, 4));
    });

    test('finds bad keys without calling anybody', () async {
      final venue = await openVenue(
        postgres,
        environment: {
          'REALM_MASTER_KEY': _masterKey,
          'POS_FISCAL_API_KEY': 'not-a-till',
        },
      );
      Future<void> save(IntegrationProvider provider, String key) async {
        final saved = await venue.boss.call(
          saveIntegrationKey,
          SaveIntegrationKeyRequest(provider: provider, key: key),
        );
        expect(saved.isOk, isTrue);
      }

      await save(.aiLlm, 'anthropic:example-model:a-key-for-the-test');
      await save(.payments, 'nobody-knows-this');
      await save(.email, 'resend:venue%40example.com:a-key-for-the-test');
      await save(.sms, 'brevo:venue%40example.com:a-key-for-emails');
      final health = await check(venue);
      for (final service in <OutsideService>[.assistant, .email]) {
        expect(
          of(health, service),
          ServiceHealthDto(service: service, isOn: true),
        );
      }
      for (final service in <OutsideService>[.payments, .till, .sms]) {
        expect(
          of(health, service),
          ServiceHealthDto(service: service, isOn: true, problem: .key),
        );
      }

      // The same database with another master key.
      final reopened = (await TavernDatabase.open(
        {
          'DATABASE_URL': venue.databaseUrl,
          'REALM_MASTER_KEY': base64.encode(List.generate(32, (i) => i + 1)),
        },
        defaultMigrations: Directory('migrations'),
        defaultAuthMigrations: Directory(
          '../../packages/realm_auth/migrations',
        ),
      ))!;
      addTearDown(reopened.close);
      expect(
        of(await reopened.health.check(), .assistant).problem,
        ServiceProblem.unreadableKey,
      );
    });

    test('reports how payments and notifications went', () async {
      final besteron = await FakeBesteron.start();
      addTearDown(besteron.close);
      final push = await TestPushService.start();
      addTearDown(push.stop);
      final venue = await openVenue(
        postgres,
        environment: {
          'REALM_MASTER_KEY': _masterKey,
          'PAYMENTS_API_KEY': FakeBesteron.key,
        },
        publicUrl: Uri.parse('https://example.com'),
        besteron: besteron.address,
        http: push.client(),
      );
      final phone = TestPushBrowser();
      await venue.waiter.call(
        subscribeToPush,
        PushSubscriptionDto(
          endpoint: phone.endpoint,
          p256dh: phone.p256dh,
          auth: phone.auth,
        ),
      );
      final provider = venue.database.paymentProvider(
        FakeBesteron.key,
        standIn: besteron.address,
      )!;
      Future<void> tryToPay() async {
        await expectLater(
          provider.check('unknown'),
          throwsA(isA<PaymentProviderException>()),
        );
      }

      var health = await check(venue);
      for (final service in <OutsideService>[.payments, .notifications]) {
        expect(
          of(health, service),
          ServiceHealthDto(service: service, isOn: true),
        );
      }

      const table = GuestTableDto(name: '12', zone: null);
      besteron.readSecret = 'changed';
      await tryToPay();
      push.statuses.add(400);
      await venue.database.push.notify(.order, table: table);
      health = await check(venue);
      expect(of(health, .payments).problem, ServiceProblem.key);
      expect(of(health, .payments).detail, 'passive answered with 401.');
      expect(of(health, .payments).workedAt, isNull);
      expect(of(health, .notifications).problem, ServiceProblem.failed);

      // A payment from before the key was changed says nothing about today's.
      final old = venue.database.paymentProvider(
        'besteron:42:pay:changed',
        standIn: besteron.address,
      )!;
      besteron.nextId = 'known';
      await old.open(_payment);
      expect((await old.check('known')).status, OnlinePaymentStatus.pending);
      health = await check(venue);
      expect(of(health, .payments).problem, ServiceProblem.key);

      besteron.isDown = true;
      await tryToPay();
      push.statuses.add(410); // This phone is gone, but the service works.
      await venue.database.push.notify(.order, table: table);
      health = await check(venue);
      expect(of(health, .payments).problem, ServiceProblem.unavailable);
      expect(of(health, .notifications).problem, isNull);
      expect(of(health, .notifications).workedAt, isNotNull);
    });

    test('follows the weather once the venue wants it', () async {
      final venue = await openVenue(postgres);
      final weather = venue.database.health.watchWeather(_FakeWeather());
      expect(
        of(await check(venue), .weather),
        ServiceHealthDto(service: .weather, isOn: true),
      );
      await expectLater(weather.fetch(), throwsA(isA<WeatherException>()));
      final seen = of(await check(venue), .weather);
      expect(seen.problem, ServiceProblem.unavailable);
      expect(seen.detail, 'Down.');
      expect(seen.failedAt, isNotNull);
    });
  });
}
