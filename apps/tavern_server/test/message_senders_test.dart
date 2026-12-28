import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

final _account = 'AC${'a' * 32}';
const _message = OutgoingMessage(
  id: 'message-1',
  to: 'guest@example.com',
  fromName: 'Café "Example" <x>',
  subject: 'Hello',
  text: 'Your table',
);
const _text = OutgoingMessage(
  id: 'message-1',
  to: '015550123',
  fromName: 'Example Venue',
  subject: 'Hello',
  text: 'Miza je proščena',
);

void main() {
  late http.Request request;
  var answer = http.Response('{}', 201);
  setUp(() => answer = http.Response('{}', 201));
  final client = MockClient((asked) async {
    request = asked;
    return answer;
  });
  MessageSender open(MessageChannel channel, String key) =>
      openMessageSender(channel, key, client: client)!;
  Map<String, Object?> body() =>
      jsonDecode(request.body) as Map<String, Object?>;
  Future<MessageException> failure(MessageSender sender) async {
    try {
      await sender.send(_message);
    } on MessageException catch (e) {
      return e;
    }
    fail('It was sent.');
  }

  test('sends an email through Resend', () async {
    await open(.email, 'resend:venue%40example.com:secret').send(_message);
    expect('${request.url}', 'https://api.resend.com/emails');
    expect(request.headers['authorization'], 'Bearer secret');
    expect(request.headers['idempotency-key'], 'message-1');
    expect(request.followRedirects, isFalse);
    expect(body(), {
      'from': '"Café Example x" <venue@example.com>',
      'to': ['guest@example.com'],
      'subject': 'Hello',
      'text': 'Your table',
    });
  });

  test('sends an email through Brevo', () async {
    await open(.email, 'brevo:venue%40example.com:secret').send(_message);
    expect('${request.url}', 'https://api.brevo.com/v3/smtp/email');
    expect(request.headers['api-key'], 'secret');
    expect(body(), {
      'sender': {'email': 'venue@example.com', 'name': 'Café "Example" <x>'},
      'to': [
        {'email': 'guest@example.com'},
      ],
      'subject': 'Hello',
      'textContent': 'Your table',
    });
  });

  test('sends a text message through Twilio', () async {
    await open(.sms, 'twilio:Example:%2B386:$_account:secret').send(_text);
    expect(
      '${request.url}',
      'https://api.twilio.com/2010-04-01/Accounts/$_account/Messages.json',
    );
    expect(
      request.headers['authorization'],
      'Basic ${base64.encode(utf8.encode('$_account:secret'))}',
    );
    expect(request.bodyFields, {
      'To': '+38615550123',
      'From': 'Example',
      'Body': 'Miza je proscena',
    });
    final service = 'MG${'b' * 32}';
    await open(.sms, 'twilio:$service:1:$_account:secret').send(_text);
    expect(request.bodyFields['MessagingServiceSid'], service);
    expect(request.bodyFields, isNot(contains('From')));
  });

  test('sends a text message through Brevo', () async {
    final sender = open(.sms, 'brevo:Example:386:secret');
    await sender.send(_text);
    expect('${request.url}', 'https://api.brevo.com/v3/transactionalSMS/send');
    expect(request.headers['api-key'], 'secret');
    expect(body(), {
      'sender': 'Example',
      'recipient': '+38615550123',
      'content': 'Miza je proscena',
      'type': 'transactional',
      'unicodeEnabled': false,
    });
    await sender.send(
      const OutgoingMessage(
        id: '2',
        to: '+15550100123',
        fromName: '',
        subject: '',
        text: 'Кафе č',
      ),
    );
    expect(body()['recipient'], '+15550100123');
    expect(body()['content'], 'Кафе č');
    expect(body()['unicodeEnabled'], isTrue);
  });

  test('knows no other keys', () {
    for (final (channel, key) in <(MessageChannel, String)>[
      (.email, 'secret'),
      (.email, 'resend:secret'),
      (.email, 'resend:not-an-address:secret'),
      (.email, 'resend:venue%40example.com:se%0Acret'),
      (.email, 'brevo:Example:386:secret'),
      (.sms, 'brevo:venue%40example.com:secret'),
      (.sms, 'brevo:Much too long a name:386:secret'),
      (.sms, 'brevo:Example:0:secret'),
      (.sms, 'twilio:Example:386:..%2F..:secret'),
      (.sms, 'resend:venue%40example.com:secret'),
      (.sms, 'brevo:MG${'b' * 32}:386:secret'), // An id at Twilio.
    ]) {
      expect(
        openMessageSender(channel, key, client: client),
        isNull,
        reason: key,
      );
    }
  });

  test('says what is wrong, without what the service said', () async {
    final resend = open(.email, 'resend:venue%40example.com:secret');
    final brevo = open(.email, 'brevo:venue%40example.com:secret');
    final twilio = open(.sms, 'twilio:Example:386:$_account:secret');
    for (final (sender, status, json, problem, canRetry)
        in <(MessageSender, int, Object?, ServiceProblem?, bool)>[
          (resend, 401, null, .key, false),
          (resend, 403, {'name': 'validation_error'}, .failed, false),
          (resend, 403, {'name': 'suspended_api_key'}, .key, false),
          (resend, 429, {'name': 'rate_limit_exceeded'}, .limit, true),
          (resend, 429, {'name': 'daily_quota_exceeded'}, .limit, false),
          (resend, 500, null, .unavailable, false),
          (resend, 400, {'name': 'validation_error'}, null, false),
          (resend, 422, {'name': 'validation_error'}, null, false),
          (resend, 401, {'name': 'validation_error'}, .key, false),
          (resend, 409, {'name': 'invalid_idempotent_request'}, null, false),
          (resend, 422, {'name': 'invalid_parameter'}, null, false),
          (resend, 503, null, .unavailable, false),
          (brevo, 400, {'code': 'not_enough_credits'}, .limit, false),
          (brevo, 400, {'code': 'invalid_parameter'}, null, false),
          (brevo, 503, null, .unavailable, false),
          (brevo, 429, null, .limit, true),
          (twilio, 400, {'code': 21211}, null, false),
          (twilio, 400, {'code': 21617}, null, false),
          (twilio, 503, null, .unavailable, false),
          (twilio, 400, {'code': 21606}, .failed, false),
          (twilio, 302, null, .failed, false),
        ]) {
      answer = http.Response(
        jsonEncode({...?json as Map?, 'message': 'No guest@example.com here'}),
        status,
      );
      final e = await failure(sender);
      expect((e.problem, e.canRetry), (problem, canRetry), reason: '$json');
      expect('$e', contains('$status'));
      expect('$e', isNot(contains('guest')));
    }
    answer = http.Response(jsonEncode({'code': 'guest@example.com'}), 400);
    expect('${await failure(brevo)}', isNot(contains('guest')));
  });

  test('tries again only if there was no connection', () async {
    for (final (error, wasConnected) in <(Exception, bool)>[
      (const SocketException('Failed host lookup'), false),
      (
        const SocketException('', osError: OSError('Connection refused', 111)),
        false,
      ),
      (const HandshakeException(), false),
      for (final code in [32, 103, 104, 110, 10060])
        (SocketException('', osError: OSError('', code)), true),
      (const SocketException('Something'), true),
      (http.ClientException('Connection closed'), true),
      (TimeoutException(''), true),
    ]) {
      for (final (channel, key) in <(MessageChannel, String)>[
        (.email, 'resend:venue%40example.com:secret'),
        (.email, 'brevo:venue%40example.com:secret'),
        (.sms, 'brevo:Example:386:secret'),
        (.sms, 'twilio:Example:386:$_account:secret'),
      ]) {
        final sender = openMessageSender(
          channel,
          key,
          client: MockClient((_) async => throw error),
        )!;
        final e = await failure(sender);
        expect(e.problem, ServiceProblem.unavailable);
        expect(e.canRetry, !wasConnected, reason: '$key: $error');
      }
    }
  });
}
