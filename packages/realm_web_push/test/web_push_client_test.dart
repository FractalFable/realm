import 'dart:async';
import 'dart:io';

import 'package:realm_web_push/realm_web_push.dart';
import 'package:test/test.dart';

void main() {
  late HttpServer service;
  late WebPushClient client;
  late DateTime now;
  late Future<void> Function(HttpRequest request) answer;
  final requests =
      <({String path, Map<String, String?> headers, int length})>[];

  setUp(() async {
    requests.clear();
    now = DateTime.utc(2030);
    answer = (request) async => request.response.statusCode = 201;
    service = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
      ..listen((request) async {
        final body = await request.fold(0, (sum, part) => sum + part.length);
        requests.add((
          path: '${request.uri}',
          headers: {
            for (final name in [
              'ttl',
              'urgency',
              'content-encoding',
              'authorization',
              'host',
            ])
              name: request.headers.value(name),
          },
          length: body,
        ));
        await answer(request);
        await request.response.close();
      });
    client = WebPushClient(
      key: SenderKey.generate(),
      contact: Uri.parse('https://example.com'),
      timeout: const Duration(milliseconds: 500),
      clock: () => now,
      // Stands in for every push service, without TLS.
      http: HttpClient()
        ..findProxy = null
        ..connectionFactory = (_, _, _) =>
            Socket.startConnect(service.address, service.port),
    );
  });
  tearDown(() async {
    client.close();
    await service.close(force: true);
  });

  final subscription = PushSubscription.tryParse(
    endpoint: 'https://web.push.apple.com/abc?d=1',
    p256dh: SenderKey.generate().publicKey,
    auth: 'BTBZMqHH6r4Tts7J_aSIgg',
  )!;
  Future<PushOutcome> send() =>
      client.send(subscription, 'Hello', life: const Duration(minutes: 5));

  test('sends what a push service wants to know', () async {
    expect(await send(), PushOutcome.sent);
    final (:path, :headers, :length) = requests.single;
    expect(path, '/abc?d=1');
    expect(headers, {
      'ttl': '300',
      'urgency': 'high',
      'content-encoding': 'aes128gcm',
      'authorization': startsWith('vapid t='),
      'host': 'web.push.apple.com',
    });
    expect(length, 86 + 'Hello'.length + 1 + 16);
  });

  test('proves who it is with the same signature for six hours', () async {
    String? last() => requests.last.headers['authorization'];
    await send();
    final first = last();
    now = now.add(const Duration(hours: 5));
    await send();
    expect(last(), first);
    now = now.add(const Duration(hours: 1));
    await send();
    final second = last();
    expect(second, isNot(first));
    now = now.subtract(const Duration(days: 3)); // The clock was wrong.
    await send();
    expect(last(), isNot(second));
  });

  test('signs for no more than 100 hosts at a time', () async {
    PushSubscription at(int number) => .tryParse(
      endpoint: 'https://h$number.push.apple.com/abc',
      p256dh: SenderKey.generate().publicKey,
      auth: 'BTBZMqHH6r4Tts7J_aSIgg',
    )!;
    Future<PushOutcome> sendTo(int number) =>
        client.send(at(number), '', life: const Duration(minutes: 5));
    for (var i = 0; i < 100; i++) {
      expect(await sendTo(i), PushOutcome.sent);
    }
    expect(await sendTo(100), PushOutcome.unavailable);
    expect(await sendTo(0), PushOutcome.sent);
    now = now.add(const Duration(hours: 6));
    expect(await sendTo(100), PushOutcome.sent);
  });

  test('says what became of it', () async {
    for (final (status, outcome) in const [
      (200, PushOutcome.sent),
      (404, PushOutcome.gone),
      (410, PushOutcome.gone),
      (429, PushOutcome.unavailable),
      (503, PushOutcome.unavailable),
      (400, PushOutcome.refused),
      (403, PushOutcome.refused),
    ]) {
      answer = (request) async => request.response.statusCode = status;
      expect(await send(), outcome, reason: '$status');
    }
  });

  test('follows no redirect', () async {
    answer = (request) async => request.response
      ..statusCode = 307
      ..headers.set('location', '/other');
    expect(await send(), PushOutcome.refused);
    expect(requests, hasLength(1));
  });

  test('waits neither for a slow service nor for one that is away', () async {
    final done = Completer<void>();
    answer = (_) => done.future;
    expect(await send(), PushOutcome.unavailable);
    done.complete();
    answer = (request) async {
      request.response.write('x');
      await request.response.flush();
      await Future<void>.delayed(const Duration(seconds: 2));
    };
    expect(await send(), PushOutcome.sent);
    await service.close(force: true);
    expect(await send(), PushOutcome.unavailable);
  });
}
