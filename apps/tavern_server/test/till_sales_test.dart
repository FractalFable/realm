import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'open_venue.dart';

/// Knows the sales of some days, and fails for others.
class _FakeReports(
  final Map<String, Object> days, {
  @override final String tillId = 'till',
}) implements TillReports {
  /// Answers wait for this.
  Completer<void>? gate;
  final List<String> asked = [];

  @override
  Future<TillDay> salesOn(DateTime day) async {
    final date = _date(day);
    asked.add(date);
    await gate?.future;
    return switch (days[date]) {
      final TillDay sales => sales,
      final FiscalException error => throw error,
      _ => _sales(0),
    };
  }
}

String _date(DateTime day) => day.toIso8601String().substring(0, 10);

/// A day on which [count] beers were sold.
TillDay _sales(int count, {bool hasHours = true}) => TillDay(
  currencyCode: 'EUR',
  articles: [
    if (count > 0)
      (
        articleId: '42',
        name: 'Beer',
        thousandths: count * 1000 + 500,
        net: count * 311,
        gross: count * 380,
      ),
  ],
  payments: [if (count > 0) (methodId: '1', name: 'Cash', gross: count * 380)],
  hours: [
    if (count > 0 && hasHours) (hour: 18, receipts: count, gross: count * 380),
  ],
);

void main() {
  group('eBlagajna', () {
    late Map<String, Object?> reports;
    String? next;
    late List<Uri> asked;
    late EblagajnaReports till;
    setUp(() async {
      asked = [];
      next = null;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        await request.drain<void>();
        final name = request.uri.pathSegments.last;
        if (name != 'token') {
          asked.add(request.uri);
        }
        request.response.write(
          jsonEncode(
            name == 'token'
                ? {'access_token': 'x', 'expires_in': 3600}
                : {'results': reports[name], 'next': next},
          ),
        );
        await request.response.close();
      });
      final client = EblagajnaClient(
        EblagajnaAccount(
          server: Uri(scheme: 'http', host: '127.0.0.1', port: server.port),
          businessId: 'venue-1',
          clientId: 'c',
          clientSecret: 's',
        ),
      );
      addTearDown(client.close);
      till = EblagajnaReports(client);
      // Numbers come as numbers and as text.
      reports = {
        'article': [
          {
            'article_id': 42,
            'article_name': ' Beer ',
            'qty': '2.500',
            'neto': 7.79,
            'bruto': '9.50',
          },
          {
            'article_id': '42',
            'article_name': 'Beer',
            'qty': -1,
            'neto': '-3,11',
            'bruto': -3.8,
          },
          {'article_name': 'Total', 'qty': null, 'neto': 4.68, 'bruto': 5.7},
          {'article_id': null, 'qty': '1.5', 'neto': 4.68, 'bruto': 5.7},
        ],
        'payment': [
          {'payment_id': 1, 'payment_name': 'Cash', 'bruto': 5.7},
          {'payment_id': null, 'payment_name': 'Voucher', 'bruto': 1},
        ],
        'time': [
          {'hour_range': '07 - 08', 'count': '2', 'bruto': '5.70'},
        ],
      };
    });

    test('reads one day, without the row that adds up the others', () async {
      final day = await till.salesOn(DateTime.utc(2026, 12, 3));
      expect(day.articles, [
        (
          articleId: '42',
          name: 'Beer',
          thousandths: 1500,
          net: 468,
          gross: 570,
        ),
      ]);
      expect(day.payments, [
        (methodId: '1', name: 'Cash', gross: 570),
        (methodId: 'Voucher', name: 'Voucher', gross: 100),
      ]);
      expect(day.hours, [(hour: 7, receipts: 2, gross: 570)]);
      expect(day.isComplete, isTrue);
      expect(
        [for (final uri in asked) uri.path],
        [
          for (final report in ['article', 'payment', 'time'])
            '/v1/bu/venue-1/instant_reports/$report',
        ],
      );
      for (final uri in asked) {
        expect(uri.queryParameters, {
          'from_date': '2026-12-03',
          'to_date': '2026-12-03',
        });
      }
    });

    test('a day without sales is empty', () async {
      reports = {
        'article': [
          {'article_name': 'Total', 'qty': null, 'neto': 0, 'bruto': '0.00'},
        ],
        'payment': <Object>[],
        'time': [
          {'hour_range': null, 'count': 0, 'bruto': null},
        ],
      };
      final day = await till.salesOn(DateTime.utc(2026, 12, 3));
      expect([...day.articles, ...day.payments, ...day.hours], isEmpty);
    });

    test('a part of a report is not a day', () async {
      final day = DateTime.utc(2026, 12, 3);
      next = '?page=2';
      await expectLater(till.salesOn(day), throwsA(isA<FiscalUnavailable>()));
      next = '';
      expect((await till.salesOn(day)).isComplete, isTrue);
    });

    test('rather gives no day than a wrong one', () async {
      final day = DateTime.utc(2026, 12, 3);
      for (final (report, rows) in [
        ('article', null),
        ('article', ['Beer']),
        // Other names than expected are not a closed venue.
        (
          'article',
          [
            {'name': 'Beer', 'qty': 1, 'neto': 1, 'bruto': 1},
          ],
        ),
        (
          'time',
          [
            {'hour': 7, 'receipts': 1, 'gross': 1},
          ],
        ),
        (
          'article',
          [
            {
              'article_id': 1,
              'article_name': 'Beer',
              'qty': 'many',
              'neto': 1,
              'bruto': 1,
            },
          ],
        ),
        (
          'payment',
          [
            {'payment_id': 1, 'payment_name': 'Cash', 'bruto': null},
          ],
        ),
        (
          'time',
          [
            {'hour_range': 'evening', 'count': 1, 'bruto': 1},
          ],
        ),
        (
          'time',
          [
            {'hour_range': '24 - 25', 'count': 1, 'bruto': 1},
          ],
        ),
      ]) {
        final good = reports[report];
        reports[report] = rows;
        await expectLater(
          till.salesOn(day),
          throwsA(isA<FiscalUnavailable>()),
          reason: '$report $rows',
        );
        reports[report] = good;
      }
    });
  });

  group('the worker', () {
    late TestPostgres postgres;
    setUpAll(() async => postgres = await TestPostgres.start());
    tearDownAll(() => postgres.stop());

    late Pool<void> pool;
    late TillSalesRepository repository;
    late DateTime now;
    late List<Object> errors;
    setUp(() async {
      errors = [];
      pool = openDatabase((await openVenue(postgres)).databaseUrl);
      addTearDown(pool.close);
      repository = TillSalesRepository(pool);
      now = DateTime.utc(2026, 12, 24, 9);
    });
    TillSalesWorker workerFor(
      TillReports? till, {
      Duration pause = const Duration(minutes: 30),
    }) => TillSalesWorker(
      repository,
      till: () async => till,
      onError: errors.add,
      now: () => now,
      pause: pause,
    );
    Future<List<List<Object?>>> rows(String sql) async => [
      for (final row in await pool.execute(sql)) [...row],
    ];

    /// The sum of each table.
    Future<List<Object?>> stored() async => (await rows('''
SELECT (SELECT sum(gross_minor_units)::int FROM till_article_sales),
  (SELECT sum(gross_minor_units)::int FROM till_payments),
  (SELECT sum(gross_minor_units)::int FROM till_hours)''')).single;

    test('reads the last month once, the latest day first', () async {
      final till = _FakeReports({
        for (var day = 1; day <= 31; day++)
          _date(DateTime.utc(2026, 11, 22 + day)): _sales(day),
      });
      await workerFor(null).runOnce();
      expect(await repository.latestDay('till'), isNull);
      await workerFor(till).runOnce();
      expect(till.asked, hasLength(TillSalesWorker.daysBack));
      expect(till.asked.first, '2026-12-23');
      expect(till.asked.last, '2026-11-23');
      expect(_date((await repository.latestDay('till'))!), '2026-12-23');
      expect(
        await rows(
          'SELECT quantity::text, net_minor_units, gross_minor_units, '
          "article_name FROM till_article_sales WHERE day = '2026-12-23'",
        ),
        [
          ['31.500', 31 * 311, 31 * 380, 'Beer'],
        ],
      );
      expect(await rows('SELECT sum(receipts)::int FROM till_hours'), [
        [31 * 32 ~/ 2],
      ]);

      till.asked.clear();
      await workerFor(till).runOnce();
      expect(till.asked, isEmpty);
      now = now.add(const Duration(days: 1));
      await workerFor(till).runOnce();
      expect(till.asked, ['2026-12-24']);
    });

    test('reads empty days again for a while, and never empties one', () async {
      final till = _FakeReports({'2026-12-23': _sales(2, hasHours: false)});
      await workerFor(till).runOnce();
      till.asked.clear();
      await workerFor(till).runOnce();
      expect(till.asked, isEmpty); // Not at once.

      Future<void> later() async {
        await pool.execute(
          "UPDATE till_days SET read_at = read_at - interval '3 hours'",
        );
        await workerFor(till).runOnce();
      }

      till.days['2026-12-23'] = _sales(0);
      await later();
      expect(till.asked, ['2026-12-23', '2026-12-22', '2026-12-21']);
      expect(await stored(), [760, 760, null]);
      expect(_date((await repository.latestDay('till'))!), '2026-12-23');

      till.days['2026-12-23'] = _sales(3);
      await later();
      till.asked.clear();
      await later();
      expect(till.asked, ['2026-12-22', '2026-12-21']);
      expect(await stored(), [1140, 1140, 1140]);
      till.days['2026-12-23'] = _sales(0);
      await repository.save('till', DateTime.utc(2026, 12, 23), _sales(0));
      expect(await stored(), [1140, 1140, 1140]);
    });

    test('one bad day does not keep the others waiting', () async {
      final till = _FakeReports({
        '2026-12-23': _sales(1),
        '2026-12-22': const FiscalUnavailable('Bad.'),
      });
      await workerFor(till).runOnce();
      expect(errors, ['2026-12-22: FiscalException(Bad.)']);
      expect(till.asked, hasLength(31));
      till.asked.clear();
      till.days['2026-12-22'] = _sales(1);
      await workerFor(till).runOnce();
      expect(till.asked, ['2026-12-22']);
    });

    test('gives up for now when nothing works', () async {
      final till = _FakeReports({
        for (var day = 1; day <= 23; day++)
          _date(DateTime.utc(2026, 12, day)): const FiscalUnavailable(),
      });
      await workerFor(till).runOnce();
      expect(till.asked, hasLength(3));
      till.asked.clear();
      till.days['2026-12-23'] = const FiscalAccessDenied();
      await workerFor(till).runOnce();
      expect(till.asked, ['2026-12-23']);
    });

    test('reads everything again from another till', () async {
      await workerFor(_FakeReports({'2026-12-22': _sales(1)})).runOnce();
      final other = _FakeReports({'2026-12-21': _sales(2)}, tillId: 'other');
      await workerFor(other).runOnce();
      expect(other.asked, hasLength(31));
      expect(await repository.latestDay('till'), isNull);
      expect(_date((await repository.latestDay('other'))!), '2026-12-21');
      expect(await rows('SELECT day::text, receipts FROM till_hours'), [
        ['2026-12-21', 2],
      ]);
    });

    test('works by itself, one round at a time, until it is stopped', () async {
      final till = _FakeReports({'2026-12-23': const FiscalUnavailable()});
      final worker = workerFor(till, pause: const Duration(milliseconds: 20))
        ..start()
        ..start();
      // The next round comes, although this one had a failure.
      while (till.asked.where((day) => day == '2026-12-23').length < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(till.asked.take(31).toSet(), hasLength(31));

      final gate = till.gate = Completer<void>();
      final before = till.asked.length;
      while (till.asked.length == before) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      now = now.add(const Duration(days: 5));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(till.asked, hasLength(before + 1));
      final stopped = worker.stop();
      till.days['2026-12-23'] = _sales(4);
      gate.complete();
      await stopped;
      expect(_date((await repository.latestDay('till'))!), '2026-12-23');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(till.asked, hasLength(before + 1));
    });

    test('looks again at once for a new key', () async {
      final till = _FakeReports({'2026-12-23': const FiscalAccessDenied()});
      final worker = workerFor(till)..runSoon();
      addTearDown(worker.stop);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(till.asked, isEmpty); // It has not started yet.
      final gate = till.gate = Completer<void>();
      worker.start();
      while (till.asked.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      worker.runSoon();
      till.days['2026-12-23'] = _sales(1);
      gate.complete();
      while (till.asked.length < 31) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }

      now = now.add(const Duration(days: 1));
      worker.runSoon();
      while (!till.asked.contains('2026-12-24')) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });

    test('stops between two days', () async {
      final till = _FakeReports({});
      final gate = till.gate = Completer<void>();
      final worker = workerFor(till)..start();
      while (till.asked.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final stopped = worker.stop();
      gate.complete();
      await stopped;
      expect(till.asked, ['2026-12-23']);
    });
  });

  test('a day is finished when it is over in Slovenia', () {
    for (final (now, day) in [
      ('2026-12-24T02:59:00Z', '2026-12-22'),
      ('2026-12-24T03:00:00Z', '2026-12-23'),
      ('2027-01-01T12:00:00Z', '2026-12-31'),
    ]) {
      final last = TillSalesWorker.lastFinishedDay(DateTime.parse(now));
      expect(_date(last), day, reason: now);
    }
  });
}
