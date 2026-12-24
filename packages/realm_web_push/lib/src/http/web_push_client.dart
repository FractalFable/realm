import 'dart:async';
import 'dart:io';

import '../crypto/push_subscription.dart';
import '../crypto/sender_key.dart';

/// What became of a notification.
enum PushOutcome {
  /// The push service has taken it. Whether it arrives, nobody says.
  sent,

  /// This subscription will never work again. Forget it.
  gone,

  /// The push service could not take it now. Trying again may help.
  unavailable,

  /// The push service refused it, and would do so again.
  refused,
}

/// Sends notifications to the push services of browsers.
class WebPushClient({
  /// Proves who sends them.
  required final SenderKey _key,

  /// Where a push service reaches the operator: an `https` or `mailto` address.
  required final Uri _contact,

  /// How long to wait for a push service.
  final Duration _timeout = const Duration(seconds: 10),
  final DateTime Function() _clock = DateTime.now,
  HttpClient? http,
}) {
  final HttpClient _http = (http ?? HttpClient())..connectionTimeout = _timeout;

  static const _reuse = Duration(hours: 6);

  /// How many hosts get a signature at a time. Clients choose the hosts, so
  /// there has to be a limit. Browsers use fewer than ten.
  static const _maxHosts = 100;

  /// One for each host. Apple wants the same one for at least an hour.
  final Map<String, ({String header, DateTime renewAt})> _authorizations = {};

  /// Sends [text] to the browser with this [subscription], encrypted.
  ///
  /// The push service keeps it for [life] if the browser is offline. This never
  /// throws because of the network or of the push service.
  Future<PushOutcome> send(
    PushSubscription subscription,
    String text, {
    required Duration life,
  }) async {
    final body = subscription.encrypt(text);
    final authorization = _authorize(subscription.endpoint.origin);
    if (authorization == null) {
      return .unavailable;
    }
    try {
      return await _post(
        subscription.endpoint,
        body,
        life,
        authorization,
      ).timeout(_timeout);
    } on TimeoutException {
      return .unavailable;
    } on IOException {
      return .unavailable;
    }
  }

  Future<PushOutcome> _post(
    Uri endpoint,
    List<int> body,
    Duration life,
    String authorization,
  ) async {
    final request = await _http.postUrl(endpoint);
    // Also when nobody waits any more, or the connection would stay open.
    final giveUp = Timer(_timeout, request.abort);
    try {
      request
        ..followRedirects =
            false // It could lead into our own network.
        ..contentLength = body.length
        ..headers.set('TTL', '${life.inSeconds}')
        ..headers.set('Urgency', 'high')
        ..headers.set(HttpHeaders.contentEncodingHeader, 'aes128gcm')
        ..headers.set(HttpHeaders.contentTypeHeader, 'application/octet-stream')
        ..headers.set(HttpHeaders.authorizationHeader, authorization)
        ..add(body);
      final response = await request.close();
      // Nobody needs the rest, however long it is.
      unawaited(response.listen(null, onError: (_) {}).cancel());
      return _outcome(response.statusCode);
    } finally {
      giveUp.cancel();
    }
  }

  /// The header for the host in [audience], or `null` if there are too many.
  String? _authorize(String audience) {
    final now = _clock();
    // Those from the future are from before somebody corrected the clock.
    _authorizations.removeWhere(
      (_, known) =>
          !now.isBefore(known.renewAt) ||
          known.renewAt.difference(now) > _reuse,
    );
    if (_authorizations[audience] case final known?) {
      return known.header;
    }
    if (_authorizations.length >= _maxHosts) {
      return null;
    }
    final header = _key.authorize(
      audience: audience,
      expiresAt: now.add(const Duration(hours: 12)),
      contact: _contact,
    );
    _authorizations[audience] = (header: header, renewAt: now.add(_reuse));
    return header;
  }

  static PushOutcome _outcome(int status) => switch (status) {
    >= 200 && < 300 => .sent,
    HttpStatus.notFound || HttpStatus.gone => .gone,
    HttpStatus.tooManyRequests || >= 500 => .unavailable,
    _ => .refused,
  };

  /// Closes all connections.
  void close() => _http.close(force: true);
}
