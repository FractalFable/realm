import 'dart:convert';
import 'dart:io';

/// Plays the services that deliver emails and text messages, on this computer.
class FakeMessages._(final HttpServer _server) {
  static Future<FakeMessages> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fake = FakeMessages._(server);
    server.listen(fake._answer);
    return fake;
  }

  static const emailKey = 'resend:venue%40example.com:key-for-emails';
  static const smsKey = 'brevo:Example:386:key-for-texts';

  /// What arrived, with the path of the service.
  final List<({String path, HttpHeaders headers, Map<String, Object?> body})>
  sent = [];

  /// The next answers, instead of success.
  final List<int> statuses = [];

  /// Runs before the next answer.
  Future<void> Function()? onNext;

  Uri get address => Uri.parse('http://127.0.0.1:${_server.port}');

  Future<void> close() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final text = await utf8.decodeStream(request);
    final hook = onNext;
    onNext = null;
    await hook?.call();
    final status = statuses.isEmpty ? 201 : statuses.removeAt(0);
    if (status < 300) {
      sent.add((
        path: request.uri.path,
        headers: request.headers,
        body: jsonDecode(text) as Map<String, Object?>,
      ));
    }
    request.response
      ..statusCode = status
      ..write('{}');
    await request.response.close();
  }
}
