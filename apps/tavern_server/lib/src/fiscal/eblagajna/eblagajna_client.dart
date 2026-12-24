import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:meta/meta.dart';

import '../pos_fiscal_provider.dart';

/// Where the venue's eBlagajna is, and how to sign in there.
@immutable
class EblagajnaAccount({
  /// The address of the API without a path. Needs TLS, except on this machine.
  required final Uri server,
  required final String businessId,
  required final String clientId,
  required final String clientSecret,
}) {
  this {
    final isLocal =
        server.scheme == 'http' &&
        server.host == InternetAddress.loopbackIPv4.address;
    if ((!server.isScheme('https') && !isLocal) ||
        server.host.isEmpty ||
        server.userInfo.isNotEmpty) {
      // Without the value, which could be a secret in the wrong field.
      throw ArgumentError('Expected an https address.', 'server');
    }
    if ([businessId, clientId, clientSecret].any((part) => part.isEmpty)) {
      throw ArgumentError('Expected a business and a client.');
    }
  }

  /// Without the secret, which must not end up in a log.
  @override
  String toString() => 'EblagajnaAccount(${server.host})';
}

/// Sends requests to eBlagajna, and sorts what goes wrong into the
/// [FiscalException]s.
class EblagajnaClient(
  final EblagajnaAccount _account, {
  final Duration _timeout = const Duration(seconds: 20),
  final DateTime Function() _now = DateTime.now,
}) {
  /// Names the business that this is for, without anything secret.
  String get business => '${_account.server.host}/${_account.businessId}';

  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    // A new connection each time. The service could close an old one just as a
    // sale goes out, and then nobody would know whether it arrived.
    ..idleTimeout = Duration.zero;

  ({String value, DateTime expiresAt})? _token;

  /// Every row of the list at [path], from all its pages.
  Future<List<Map<String, Object?>>> list(String path) async {
    final rows = <Map<String, Object?>>[];
    String? last;
    for (var page = 1; page <= _maxPages; page++) {
      final json = await get([path], {'page': '$page'});
      if (json is! Map<String, Object?> || json['results'] is! List<Object?>) {
        throw const FiscalUnavailable('The answer is not a list.');
      }
      final results = json['results']! as List<Object?>;
      final text = jsonEncode(results);
      // Some lists ignore the page and always give the same.
      if (text == last) {
        break;
      }
      last = text;
      rows.addAll(results.whereType());
      if (json['next'] case null || '') {
        break;
      }
    }
    return rows;
  }

  static const _maxPages = 100;

  /// Reads the JSON at [path] below the business. A read changes nothing, so it
  /// never throws a [FiscalUnclear].
  Future<Object?> get(List<String> path, [Map<String, String>? query]) =>
      _orUnavailable(() => _call('GET', path, query: query));

  /// Sends [body] to [path] below the business. After a [FiscalUnclear], it may
  /// or may not have arrived.
  Future<Object?> post(List<String> path, [Object? body]) =>
      _call('POST', path, body: body);

  /// Takes no more requests. Those that are out still get their answer.
  void close() => _http.close();

  Future<Object?> _call(
    String method,
    List<String> path, {
    Map<String, String>? query,
    Object? body,
  }) async {
    final uri = _account.server.replace(
      pathSegments: ['v1', 'bu', _account.businessId, ...path],
      queryParameters: query,
    );
    final content = body == null
        ? null
        : (type: ContentType.json, text: jsonEncode(body));
    var answer = await _send(method, uri, content, token: await _signIn());
    if (answer.status == HttpStatus.unauthorized) {
      // The token may have been withdrawn early.
      _token = null;
      answer = await _send(method, uri, content, token: await _signIn());
    }
    return switch (answer.status) {
      >= 200 && < 300 => answer.json,
      HttpStatus.unauthorized ||
      HttpStatus.forbidden => throw FiscalAccessDenied(answer.message),
      HttpStatus.tooManyRequests => throw FiscalUnavailable(answer.message),
      // A conflict can mean that the sale is there already.
      HttpStatus.requestTimeout ||
      HttpStatus.conflict => throw FiscalUnclear(answer.message),
      >= 400 && < 500 => throw FiscalRefused(
        answer.message ?? 'HTTP ${answer.status}',
      ),
      _ => throw FiscalUnclear(answer.message ?? 'HTTP ${answer.status}'),
    };
  }

  Future<String> _signIn() async {
    if (_token case final token? when _now().isBefore(token.expiresAt)) {
      return token.value;
    }
    // Asking for a token sells nothing, so a lost answer does not matter.
    final answer = await _orUnavailable(
      () => _send('POST', _account.server.replace(path: '/oauth2/token'), (
        type: ContentType('application', 'x-www-form-urlencoded'),
        text: Uri(
          queryParameters: {
            'grant_type': 'client_credentials',
            'client_id': _account.clientId,
            'client_secret': _account.clientSecret,
            // Not in the documentation, but the service has asked for it.
            'business_uid': _account.businessId,
          },
        ).query,
      )),
    );
    if (answer.status >= 400 &&
        answer.status < 500 &&
        answer.status != HttpStatus.requestTimeout &&
        answer.status != HttpStatus.tooManyRequests) {
      throw const FiscalAccessDenied();
    }
    if (answer.json
        case {'access_token': final String value} &&
            final Map<Object?, Object?> json
        when answer.status < 300 && value.isNotEmpty) {
      // Services may leave out how long it lives. A little early, so that it
      // does not run out on the way.
      final given = num.tryParse('${json['expires_in']}');
      final life = given != null && given.isFinite ? given : 60;
      final seconds = life > 60 ? life - 30 : life / 2;
      _token = (
        value: value,
        expiresAt: _now().add(Duration(seconds: seconds.floor())),
      );
      return value;
    }
    throw FiscalUnavailable('HTTP ${answer.status}');
  }

  Future<_Answer> _send(
    String method,
    Uri uri,
    ({ContentType type, String text})? content, {
    String? token,
  }) async {
    final HttpClientRequest request;
    try {
      request = await _http.openUrl(method, uri);
    } on IOException {
      // Not even connected, so nothing was sent.
      throw const FiscalUnavailable();
    }
    try {
      return await () async {
        // Following one would send the token and the sale somewhere else.
        request.followRedirects = false;
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        if (token != null) {
          request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        }
        if (content != null) {
          final bytes = utf8.encode(content.text);
          request.headers.contentType = content.type;
          request
            ..contentLength = bytes.length
            ..add(bytes);
        }
        final response = await request.close();
        return _read(response.statusCode, await _bytes(response));
      }().timeout(_timeout);
    } on FiscalException {
      rethrow;
      // Whatever went wrong, such as a damaged answer, the request is out.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      request.abort();
      throw const FiscalUnclear();
    }
  }

  static const _maxBytes = 8 * 1024 * 1024;

  static Future<List<int>> _bytes(HttpClientResponse response) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      bytes.add(chunk);
      if (bytes.length > _maxBytes) {
        throw const FiscalUnclear('The answer is too long.');
      }
    }
    return bytes.takeBytes();
  }

  static _Answer _read(int status, List<int> bytes) {
    Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      // Whoever needs the content finds that it is missing.
    }
    return (status: status, json: json, message: _messageIn(json));
  }

  /// What the service says went wrong in [json], in one short line.
  static String? _messageIn(Object? json) {
    if (json is Map<String, Object?>) {
      for (final name in ['error_description', 'message', 'error']) {
        if (json[name] case final String text) {
          if (shortLine(text) case final line?) {
            return line;
          }
        }
      }
    }
    return null;
  }

  /// The start of [text] in one line, or `null` if it is blank.
  static String? shortLine(String text) {
    final line = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return line.isEmpty ? null : String.fromCharCodes(line.runes.take(300));
  }

  /// Runs [request], for which it does not matter whether it arrived.
  static Future<T> _orUnavailable<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on FiscalUnclear catch (e) {
      throw FiscalUnavailable(e.detail);
    }
  }
}

typedef _Answer = ({int status, Object? json, String? message});
