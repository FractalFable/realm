import 'dart:convert';
import 'dart:io' as io;

import 'package:http/http.dart' as http;
import 'package:realm_core/realm_core.dart';
import 'package:web_socket/io_web_socket.dart';
import 'package:web_socket/web_socket.dart';

import 'app_storage.dart';
import 'server_session.dart';

/// Does for an app of its own what a browser does for a page: keeps the cookies
/// of the server in [_storage], and says that requests come from the app itself.
///
/// The cookies go to no other address, also not after a redirect.
class DeviceSession(
  ClientEndpointConfig config,
  final AppStorage _storage, {
  final DateTime Function() _clock = DateTime.now,
}) implements ServerSession {
  final String _server = config.apiBaseUrl.origin;
  late final Map<String, io.Cookie> _cookies = _read();

  static const _name = 'session';

  @override
  http.Client openHttp() => _SessionClient(this);

  @override
  Future<WebSocket> connect(Uri url) async {
    try {
      return IOWebSocket.fromWebSocket(
        await io.WebSocket.connect('$url', headers: _headersFor(url)),
      );
    } on io.WebSocketException catch (e) {
      throw WebSocketException(e.message);
    }
  }

  @override
  Map<String, String>? headersFor(Uri url) => switch (_cookiesFor(url)) {
    final cookies? => {'cookie': cookies},
    null => null,
  };

  /// The server refuses what a page of another site could have sent. A browser
  /// says so itself.
  Map<String, String> _headersFor(Uri url) => {
    if (_isOwn(url)) 'origin': _server,
    ...?headersFor(url),
  };

  bool _isOwn(Uri url) => switch (url.scheme) {
    'http' || 'https' => url.origin == _server,
    'ws' => url.replace(scheme: 'http').origin == _server,
    'wss' => url.replace(scheme: 'https').origin == _server,
    _ => false,
  };

  String? _cookiesFor(Uri url) {
    if (!_isOwn(url)) {
      return null;
    }
    final now = _clock();
    final pairs = [
      for (final io.Cookie(:name, :value, :expires) in _cookies.values)
        if (expires == null || expires.isAfter(now)) '$name=$value',
    ];
    return pairs.isEmpty ? null : pairs.join('; ');
  }

  void _keep(List<String> lines) {
    if (lines.isEmpty) {
      return;
    }
    final now = _clock();
    for (final line in lines) {
      final io.Cookie cookie;
      try {
        cookie = io.Cookie.fromSetCookieValue(line);
      } on Exception {
        continue; // A browser ignores what it cannot read, too.
      }
      if (cookie.maxAge case final seconds?) {
        cookie.expires = now.add(Duration(seconds: seconds));
      }
      _cookies[cookie.name] = cookie;
    }
    _cookies.removeWhere(
      (_, cookie) => !(cookie.expires?.isAfter(now) ?? true),
    );
    final text = jsonEncode({
      'server': _server,
      'cookies': [
        for (final io.Cookie(:name, :value, :expires) in _cookies.values)
          // One without an end is only for as long as the app is open.
          if (expires != null)
            {
              'name': name,
              'value': value,
              'expires': expires.toUtc().toIso8601String(),
            },
      ],
    });
    if (!_storage.write(_name, text)) {
      _storage.remove(_name); // Better none than an old one.
    }
  }

  Map<String, io.Cookie> _read() {
    try {
      return switch (jsonDecode(_storage.read(_name) ?? 'null')) {
        {'server': final String server, 'cookies': final List<Object?> kept}
            when server == _server =>
          {
            for (final cookie in kept)
              if (cookie case {
                'name': final String name,
                'value': final String value,
                'expires': final String expires,
              })
                name: io.Cookie(name, value)..expires = DateTime.parse(expires),
          },
        _ => {},
      };
    } on Exception {
      return {}; // Damaged. The person signs in again.
    }
  }
}

class _SessionClient(final DeviceSession _session) extends http.BaseClient {
  final http.Client _http = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final isOwn = _session._isOwn(request.url);
    if (isOwn) {
      // What another address answers must not count as this server's.
      request.followRedirects = false;
      request.headers.addAll(_session._headersFor(request.url));
    }
    final response = await _http.send(request);
    if (isOwn) {
      _session._keep(response.headersSplitValues['set-cookie'] ?? const []);
    }
    return response;
  }

  @override
  void close() => _http.close();
}
