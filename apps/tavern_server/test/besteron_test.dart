import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

const _id = '01234567-89ab-cdef-0123-456789abcdef';
const _transaction = 'aaaaaaaa-0000-0000-0000-000000000001';

PaymentOrder _order({
  int amount = 460,
  String currency = 'EUR',
  String language = 'en',
}) => PaymentOrder(
  id: _id,
  amount: Money(minorUnits: amount, currencyCode: currency),
  description: 'Table 12',
  email: 'guest@example.com',
  languageCode: language,
  validFor: const Duration(minutes: 15),
  returnUrl: Uri.parse('https://example.com/t/code'),
  notificationUrl: Uri.parse('https://example.com/notify'),
);

Matcher _fails(String reason, [ServiceProblem? problem = .failed]) => throwsA(
  isA<PaymentProviderException>()
      .having((e) => e.problem, 'problem', problem)
      .having((e) => e.reason, 'reason', contains(reason))
      .having((e) => '$e', 'text', isNot(contains('secret'))),
);

void main() {
  late List<http.Request> requests;
  late Map<String, List<http.Response>> answers;
  late DateTime now;
  setUp(() {
    requests = [];
    answers = {};
    now = DateTime.utc(2030);
  });

  http.Response json(Object? body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);

  Besteron besteron([String name = 'besteron']) => Besteron.tryParse(
    '$name:42:gate-secret:passive-secret',
    clock: () => now,
    client: MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/api/v1/oauth2/token') {
        final queued = answers['token'];
        return queued != null && queued.isNotEmpty
            ? queued.removeAt(0)
            : json({
                'access_token': 'token-${requests.length}',
                'expires_in': 600,
              });
      }
      final queue = answers[request.url.path]!;
      return queue.length > 1 ? queue.removeAt(0) : queue.single;
    }),
  )!;

  final page = json({
    'data': {
      'transactionId': _transaction.toUpperCase(),
      'redirectUrl': 'https://gate.besteron.com/pay?id=1&sh=a%2Bb',
    },
  });
  void answerCheck({
    String status = 'Completed',
    Object? amount = 460,
    String currency = 'EUR',
    String id = _transaction,
  }) => answers['/api/v1/payment-intents/$_transaction'] = [
    json({
      'transaction': {
        'transactionId': id,
        'status': status,
        'paymentIntent': {
          'orderNumber': _id.replaceAll('-', ''),
          'totalAmount': amount,
          'currencyCode': currency,
        },
      },
    }),
  ];

  test('only takes its own keys', () {
    final client = MockClient((_) async => http.Response('', 500));
    for (final key in [
      'besteron:42:a',
      'besteron:42:a:b:c',
      'other:42:a:b',
      'sk-0123456789',
    ]) {
      expect(Besteron.tryParse(key, client: client), isNull);
    }
  });

  test('opens a payment page', () async {
    answers['/api/v1/payment-intents'] = [page];
    final opened = await besteron().open(_order());
    expect(opened.transactionId, _transaction);
    expect('${opened.url}', 'https://gate.besteron.com/pay?id=1&sh=a%2Bb');

    final [token, intent] = requests;
    expect('${token.url}', 'https://gate.besteron.com/api/v1/oauth2/token');
    expect(token.bodyFields, {
      'grant_type': 'client_credentials',
      'client_id': '42',
      'client_secret': 'gate-secret',
    });
    expect(intent.headers['authorization'], 'Bearer token-1');
    expect(jsonDecode(intent.body), {
      'idempotencyKey': '$_id.EN',
      'transactionType': 'SALE',
      'totalAmount': 460,
      'currencyCode': 'EUR',
      'orderNumber': '0123456789abcdef0123456789abcdef',
      'language': 'EN',
      'paymentMethods': ['CARD', 'APPLEPAY', 'GOOGLEPAY'],
      'description': 'Table 12',
      'validityTime': 900,
      'buyer': {'email': 'guest@example.com'},
      'items': [
        {'name': 'Table 12', 'type': 'ITEM', 'amount': 460, 'count': 1},
      ],
      'callback': {
        'returnUrl': 'https://example.com/t/code',
        'notificationUrl': 'https://example.com/notify',
      },
      'setting': {'hideRepeat': true},
    });
  });

  test('falls back to English for a language it refuses', () async {
    answers['/api/v1/payment-intents'] = [json(null, 400), page];
    await besteron().open(_order(language: 'sl'));
    expect(
      [
        for (final request in requests.skip(1))
          switch (jsonDecode(request.body)) {
            {'language': final Object? language, 'idempotencyKey': final key} =>
              '$language $key',
            _ => null,
          },
      ],
      ['SL $_id.SL', 'EN $_id.EN'],
    );
  });

  test('sends nobody to a page of somebody else', () async {
    for (final url in [
      'https://besteron.com.example.com/pay',
      'https://notbesteron.com/pay',
      'http://gate.besteron.com/pay',
      '',
    ]) {
      answers['/api/v1/payment-intents'] = [
        json({
          'data': {'transactionId': _transaction, 'redirectUrl': url},
        }),
      ];
      await expectLater(besteron().open(_order()), _fails('gate'));
    }
  });

  test('tells how a payment is doing', () async {
    for (final (name, status) in [
      ('Completed', OnlinePaymentStatus.paid),
      ('Created', OnlinePaymentStatus.pending),
      ('WaitingForConfirmation', OnlinePaymentStatus.pending),
      ('WaitingForCompletion', OnlinePaymentStatus.pending),
      ('ManualAttentionRequired', OnlinePaymentStatus.pending),
      ('SomethingNew', OnlinePaymentStatus.pending),
      ('Invalid', OnlinePaymentStatus.failed),
      ('Canceled', OnlinePaymentStatus.failed),
      ('Timeouted', OnlinePaymentStatus.failed),
      ('Error', OnlinePaymentStatus.failed),
      ('Closed', OnlinePaymentStatus.failed),
    ]) {
      answerCheck(status: name);
      final payment = await besteron('besteron-test').check(_transaction);
      expect(payment, (
        orderId: _id,
        amount: Money(minorUnits: 460, currencyCode: 'EUR'),
        status: status,
      ));
    }
    expect(requests.last.url.host, 'passive.snd.besteron.com');
    expect(requests.first.bodyFields['client_secret'], 'passive-secret');
  });

  test('does not believe an answer that makes no sense', () async {
    answerCheck(id: _id);
    await expectLater(besteron().check(_transaction), _fails('passive'));
    answerCheck(amount: '460');
    await expectLater(besteron().check(_transaction), _fails('passive'));
    answers['/api/v1/payment-intents/$_transaction'] = [http.Response('', 204)];
    await expectLater(besteron().check(_transaction), _fails('204'));
    answers['/api/v1/payment-intents/$_transaction'] = [
      http.Response('<html>secret</html>', 429),
    ];
    await expectLater(
      besteron().check(_transaction),
      _fails('429', .unavailable),
    );
  });

  test('counts in hundredths also without decimals', () async {
    answers['/api/v1/payment-intents'] = [page];
    await besteron().open(_order(amount: 500, currency: 'JPY'));
    final sent = jsonDecode(requests.last.body) as Map<String, Object?>;
    expect(sent['totalAmount'], 50000);
    answerCheck(amount: 50000, currency: 'JPY');
    final payment = await besteron().check(_transaction);
    expect(payment.amount, Money(minorUnits: 500, currencyCode: 'JPY'));
    answerCheck(amount: 50001, currency: 'JPY');
    await expectLater(besteron().check(_transaction), _fails('amount'));
  });

  test('keeps a token until shortly before it ends', () async {
    int tokens() =>
        requests.where((r) => r.url.path == '/api/v1/oauth2/token').length;
    answerCheck();
    final service = besteron();
    await service.check(_transaction);
    now = now.add(const Duration(seconds: 539));
    await service.check(_transaction);
    expect(tokens(), 1);
    now = now.add(const Duration(seconds: 1));
    await service.check(_transaction);
    expect(tokens(), 2);

    const path = '/api/v1/payment-intents/$_transaction';
    answers[path] = [json(null, 401), ...answers[path]!];
    await service.check(_transaction); // With a new token.
    expect(tokens(), 3);
    answers[path] = [json(null, 401)];
    await expectLater(service.check(_transaction), _fails('401', .key));
  });

  test('says when the key is wrong or nobody answers', () async {
    answers['token'] = [json(null, 401)];
    await expectLater(besteron().check(_transaction), _fails('401', .key));
    for (final error in [
      http.ClientException('secret'),
      const HandshakeException('secret'),
    ]) {
      final broken = Besteron.tryParse(
        'besteron:42:gate-secret:passive-secret',
        client: MockClient((_) => throw error),
      )!;
      await expectLater(
        broken.check(_transaction),
        _fails('cannot be reached', .unavailable),
      );
    }
  });
  test('a currency that it cannot take says nothing about Besteron', () async {
    await expectLater(
      besteron().open(_order(currency: 'KWD')),
      _fails('currency', null),
    );
    expect(requests.where((r) => !r.url.path.endsWith('token')), isEmpty);
  });
}
