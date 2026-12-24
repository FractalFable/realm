import 'dart:convert';
import 'dart:io';

import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

typedef _Call = ({String method, Uri uri, String? token, String body});

/// Stands in for eBlagajna, and answers as [answer] says.
class _FakeTill(
  final HttpServer _server,
  var (int, Object?) Function(_Call call) answer,
) {
  final List<_Call> calls = [];
  int tokens = 0;

  /// Whether to hang up instead of answering anything but a sign-in.
  bool hangsUp = false;

  /// Whether to say that an answer is compressed when it is not.
  bool isDamaged = false;

  Object? tokenLife = 3600;

  static Future<_FakeTill> start() async {
    final till = _FakeTill(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      (_) => (404, null),
    );
    till._server.listen(till._handle);
    addTearDown(() => till._server.close(force: true));
    return till;
  }

  Uri get address => Uri(scheme: 'http', host: '127.0.0.1', port: _server.port);

  Future<void> _handle(HttpRequest request) async {
    final body = await utf8.decodeStream(request);
    final (int, Object?) reply;
    if (request.uri.path == '/oauth2/token') {
      expect(Uri.splitQueryString(body), {
        'grant_type': 'client_credentials',
        'client_id': 'example client',
        'client_secret': 's&cret',
        'business_uid': 'venue-1',
      });
      reply = (
        200,
        {'access_token': 'token${++tokens}', 'expires_in': ?tokenLife},
      );
    } else {
      final call = (
        method: request.method,
        uri: request.uri,
        token: request.headers.value('authorization'),
        body: body,
      );
      calls.add(call);
      if (hangsUp) {
        (await request.response.detachSocket(writeHeaders: false)).destroy();
        return;
      }
      reply = answer(call);
    }
    request.response.statusCode = reply.$1;
    if (isDamaged && request.uri.path != '/oauth2/token') {
      request.response.headers.set('content-encoding', 'gzip');
    }
    request.response.write(jsonEncode(reply.$2));
    await request.response.close();
  }
}

FiscalSale _saleIn(String currency) => FiscalSale(
  name: 'Terrace 4',
  reference: 'Tavern 1a2b',
  currencyCode: currency,
  lines: const [
    (articleId: '42', quantity: 3, unitPrice: 335),
    (articleId: '7', quantity: 1, unitPrice: 29),
  ],
  payments: const [(methodId: '1', amount: 1000), (methodId: '2', amount: 34)],
);

final _sale = _saleIn('EUR');

void main() {
  late _FakeTill till;
  late DateTime now;
  late EblagajnaProvider provider;
  setUp(() async {
    till = await _FakeTill.start();
    now = DateTime.utc(2026, 5);
    final client = EblagajnaClient(
      EblagajnaAccount(
        server: till.address,
        businessId: 'venue-1',
        clientId: 'example client',
        clientSecret: 's&cret',
      ),
      timeout: const Duration(seconds: 2),
      now: () => now,
    );
    addTearDown(client.close);
    provider = EblagajnaProvider(client);
  });

  test('puts a paid sale into the till', () async {
    till.answer = (_) => (
      200,
      {
        'count': 1,
        'results': [
          {'id': 'sale-9', 'articles': true, 'status': 2, 'comment': null},
        ],
      },
    );
    expect(await provider.createSale(_sale), 'sale-9');
    final call = till.calls.single;
    expect(call.method, 'POST');
    expect(call.uri.path, '/v1/bu/venue-1/orders');
    expect(call.token, 'Bearer token1');
    expect(jsonDecode(call.body), {
      'name': 'Terrace 4',
      'comment': 'Tavern 1a2b',
      'price': 10.34,
      'print': true,
      'articles': [
        {'article_id': 42, 'quantity': 3, 'price': 3.35, 'price_sum': 10.05},
        {'article_id': 7, 'quantity': 1, 'price': 0.29, 'price_sum': 0.29},
      ],
      'payments': [
        {'payment_id': 1, 'price': 10.0},
        {'payment_id': 2, 'price': 0.34},
      ],
    });
  });

  test('takes only euros', () async {
    await expectLater(
      provider.createSale(_saleIn('USD')),
      throwsA(isA<FiscalRefused>()),
    );
    expect(till.calls, isEmpty);
  });

  test('uses a token until shortly before it runs out', () async {
    till.answer = (_) => (200, {'results': <Object?>[]});
    await provider.paymentMethods();
    now = now.add(const Duration(minutes: 59));
    await provider.paymentMethods();
    expect(till.tokens, 1);
    now = now.add(const Duration(seconds: 40));
    await provider.paymentMethods();
    expect(till.tokens, 2);
  });

  test('takes a token that comes with an odd life or none', () async {
    till.answer = (_) => (200, {'results': <Object?>[]});
    for (final life in ['3600', null]) {
      till.tokenLife = life;
      now = now.add(const Duration(days: 1));
      await provider.paymentMethods();
      await provider.paymentMethods();
    }
    expect(till.tokens, 2);
  });

  test('signs in again once if the token no longer works', () async {
    till.answer = (call) =>
        call.token == 'Bearer token1' ? (401, null) : (200, {'id': 5});
    expect(await provider.createSale(_sale), '5');
    expect(till.calls, hasLength(2));

    till
      ..calls.clear()
      ..answer = (_) => (401, null);
    await expectLater(
      provider.createSale(_sale),
      throwsA(isA<FiscalAccessDenied>()),
    );
    expect(till.calls, hasLength(2));
  });

  test('says whether the till can have taken a sale', () async {
    Future<Object?> failure() async {
      try {
        return await provider.createSale(_sale);
      } on FiscalException catch (e) {
        return e;
      }
    }

    for (final (reply, type, detail) in <((int, Object?), Matcher, String?)>[
      (
        (400, {'message': 'Article 7\n is disabled.'}),
        isA<FiscalRefused>(),
        'Article 7 is disabled.',
      ),
      ((403, null), isA<FiscalAccessDenied>(), null),
      ((429, null), isA<FiscalUnavailable>(), null),
      ((409, null), isA<FiscalUnclear>(), null),
      ((500, 'x'), isA<FiscalUnclear>(), 'HTTP 500'),
      ((302, null), isA<FiscalUnclear>(), 'HTTP 302'),
      (
        (200, {'results': <Object?>[]}),
        isA<FiscalUnclear>(),
        'The till gave no id for the sale.',
      ),
    ]) {
      till.answer = (_) => reply;
      final error = await failure();
      expect(error, type, reason: '$reply');
      expect((error! as FiscalException).detail, detail);
    }
    till
      ..answer = ((_) => (200, {'id': 1}))
      ..isDamaged = true;
    expect(await failure(), isA<FiscalUnclear>());
    till
      ..hangsUp = true
      ..calls.clear();
    expect(await failure(), isA<FiscalUnclear>());
    expect(till.calls, hasLength(1), reason: 'Never sent again by itself.');
    // The same trouble while reading is harmless.
    await expectLater(
      provider.paymentMethods(),
      throwsA(isA<FiscalUnavailable>()),
    );
  });

  test('nothing was sold if the till is out of reach', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close();
    final client = EblagajnaClient(
      EblagajnaAccount(
        server: Uri(scheme: 'http', host: '127.0.0.1', port: port),
        businessId: 'b',
        clientId: 'c',
        clientSecret: 's',
      ),
    );
    addTearDown(client.close);
    await expectLater(
      EblagajnaProvider(client).createSale(_sale),
      throwsA(isA<FiscalUnavailable>()),
    );
  });

  test('reads the tax codes once there are both', () async {
    Object? additional;
    till.answer = (call) {
      expect(call.uri.path, '/v1/bu/venue-1/invoice/sale%2F9');
      return (200, {'additional': additional});
    };
    for (additional in [
      null,
      {'zoi': 'abc', 'eor': null},
      {'zoi': '', 'eor': 'def'},
    ]) {
      expect(await provider.codesOf('sale/9'), isNull);
    }
    additional = {'zoi': 'abc', 'eor': 'def'};
    expect(await provider.codesOf('sale/9'), (issuer: 'abc', office: 'def'));
    till.answer = (_) => (404, null);
    expect(await provider.codesOf('sale/9'), isNull);
  });

  test('passes on why a receipt was not confirmed', () async {
    for (final fine in [
      {'zoi': 'abc', 'error': ''},
      {'zoi': 'abc', 'error': null, 'message': 'OK'},
      {'zoi': 'abc', 'error': false},
      {'zoi': 'abc', 'error': <Object?>[]},
    ]) {
      till.answer = (_) => (200, fine);
      await provider.confirm('9');
    }
    expect(till.calls.first.method, 'POST');
    for (final (error, detail) in [
      ('No certificate', 'No certificate'),
      ({'code': 5}, '{"code":5}'),
      (true, 'true'),
    ]) {
      till.answer = (_) => (
        200,
        {
          'results': [
            {'error': error},
          ],
        },
      );
      await expectLater(
        provider.confirm('9'),
        throwsA(isA<FiscalRefused>().having((e) => e.detail, 'detail', detail)),
      );
    }
    till.hangsUp = true;
    await expectLater(provider.confirm('9'), throwsA(isA<FiscalUnavailable>()));
  });

  test('lists articles from every page, and the ways to pay', () async {
    till.answer = (call) => switch (call.uri.path.split('/').last) {
      'payment_methods' => (
        200,
        {
          'results': [
            {'payment_method_id': '1', 'name': 'Cash'},
          ],
        },
      ),
      _ when call.uri.queryParameters['page'] == '2' => (
        200,
        {
          'next': 'more',
          'results': [
            {'id': 5, 'name': 'Old soup', 'enabled': false},
          ],
        },
      ),
      _ when call.uri.queryParameters['page'] == '1' => (
        200,
        {
          'next': 'more',
          'results': [
            {'id': 1, 'name': ' Beer ', 'enabled': true},
            {'id': 2, 'name': 'Old beer', 'enabled': 0},
          ],
        },
      ),
      _ => (
        200,
        {
          'next': null,
          'results': [
            {'id': 3, 'name': 'Soup'},
            {'id': 4, 'name': ''},
          ],
        },
      ),
    };
    expect(await provider.articles(), const [
      TillEntry(id: '1', name: 'Beer'),
      TillEntry(id: '3', name: 'Soup'),
    ]);
    expect(await provider.paymentMethods(), const [
      TillEntry(id: '1', name: 'Cash'),
    ]);
  });

  test('a list that ignores the page is read once', () async {
    till.answer = (_) => (
      200,
      {
        'next': 'more',
        'results': [
          {'payment_method_id': 1, 'name': 'Cash'},
        ],
      },
    );
    expect(await provider.paymentMethods(), hasLength(1));
    expect(till.calls, hasLength(2));
  });

  test('an account needs TLS, and never shows its secret', () {
    EblagajnaAccount account(String server) => EblagajnaAccount(
      server: Uri.parse(server),
      businessId: 'b',
      clientId: 'c',
      clientSecret: 'hidden',
    );
    expect('${account('https://till.example.com')}', isNot(contains('hidden')));
    for (final server in [
      'http://till.example.com',
      'x',
      'https://a:b@c.example',
    ]) {
      expect(() => account(server), throwsArgumentError);
    }
  });
}
