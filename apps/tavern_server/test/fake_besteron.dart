import 'dart:convert';
import 'dart:io';

/// Plays Besteron on this computer, with the key `besteron:42:pay:read`.
class FakeBesteron._(final HttpServer _server) {
  static Future<FakeBesteron> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fake = FakeBesteron._(server);
    server.listen(fake._answer);
    return fake;
  }

  static const key = 'besteron:42:pay:read';

  /// Every payment, by its transaction id.
  final Map<String, Map<String, Object?>> intents = {};

  /// How each payment is doing.
  final Map<String, String> statuses = {};

  /// Whether every request fails.
  bool isDown = false;

  /// The id of the next payment, if it matters.
  String? nextId;

  /// What the API key has to be.
  String readSecret = 'read';

  /// How often somebody asked about a payment.
  int checks = 0;

  Uri get address => Uri.parse('http://127.0.0.1:${_server.port}');

  Future<void> close() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final text = await utf8.decodeStream(request);
    final [service, ..., last] = request.uri.pathSegments;
    final secret = service == 'gate' ? 'pay' : readSecret;
    final (int status, Object? json) = isDown
        ? (500, null)
        : last == 'token'
        ? Uri.splitQueryString(text)['client_secret'] == secret
              ? (200, {'access_token': secret, 'expires_in': 600})
              : (401, null)
        : request.headers.value('authorization') != 'Bearer $secret'
        ? (401, null)
        : service == 'gate'
        ? _open(jsonDecode(text) as Map<String, Object?>)
        : _check(last);
    request.response.statusCode = status;
    if (json != null) {
      request.response.write(jsonEncode(json));
    }
    await request.response.close();
  }

  (int, Object?) _open(Map<String, Object?> intent) {
    final id = nextId ?? 'transaction-${intents.length + 1}';
    nextId = null;
    intents[id] = intent;
    statuses[id] = 'Created';
    return (
      200,
      {
        'data': {'transactionId': id, 'redirectUrl': '$address/pay/$id'},
      },
    );
  }

  (int, Object?) _check(String id) {
    checks++;
    return intents.containsKey(id)
        ? (
            200,
            {
              'transaction': {
                'transactionId': id,
                'status': statuses[id],
                'paymentIntent': intents[id],
              },
            },
          )
        : (204, null);
  }
}
