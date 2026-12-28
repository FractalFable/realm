import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'message_sender.dart';

const _timeout = Duration(seconds: 15);

/// How Linux, macOS, and Windows say that nobody answers at an address.
const _refused = {111, 61, 10061};

/// Posts to [url] with either [json] or [form]. Returns if the service has taken
/// the message, and otherwise throws a [MessageException].
///
/// [explain] knows the service's own names for what can go wrong. If it returns
/// `null`, the status decides.
///
/// It can be tried again only if the service has certainly not taken it. Not even
/// an idempotency key makes that safe otherwise, because by the next try the
/// venue can have another account.
Future<void> postMessage(
  http.Client client,
  Uri url, {
  required Map<String, String> headers,
  Map<String, Object?>? json,
  Map<String, String>? form,
  MessageException? Function(int status, String code, String reason)? explain,
}) async {
  final request = http.Request('POST', url)
    // The key must not follow to another address.
    ..followRedirects = false
    ..headers.addAll(headers);
  if (json != null) {
    request
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode(json);
  } else {
    request.bodyFields = form ?? const {};
  }
  final http.Response response;
  try {
    response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(_timeout);
  } on TimeoutException {
    throw MessageException(.unavailable, '${url.host} did not answer in time.');
  } on Exception catch (e) {
    throw MessageException(
      .unavailable,
      '${url.host} cannot be reached.',
      canRetry: _neverConnected(e),
    );
  }
  final status = response.statusCode;
  if (status >= 200 && status < 300) {
    return;
  }
  // Not what else the service said, which can quote the guest's address.
  final code = _codeIn(response.bodyBytes);
  final reason =
      '${url.host} answered with $status${code == null ? '' : ' ($code)'}.';
  throw (code == null ? null : explain?.call(status, code, reason)) ??
      switch (status) {
        401 => MessageException(.key, reason),
        402 => MessageException(.limit, reason),
        429 => MessageException(.limit, reason, canRetry: true),
        // Something in front of the service can say this after the service has
        // taken the message.
        >= 500 => MessageException(.unavailable, reason),
        _ => MessageException(.failed, reason),
      };
}

/// Whether [error] is from before there was a connection. An open one can break
/// in many ways, after the message was through.
bool _neverConnected(Exception error) => switch (error) {
  HandshakeException() => true,
  SocketException(:final message, :final osError) =>
    message.startsWith('Failed host lookup') ||
        _refused.contains(osError?.errorCode),
  _ => false,
};

/// The service's short name or number for an error.
String? _codeIn(List<int> body) {
  try {
    if (jsonDecode(utf8.decode(body)) case final Map<String, Object?> json) {
      final code = '${json['code'] ?? json['name'] ?? ''}';
      return RegExp(r'^[a-z0-9_]{1,40}$').hasMatch(code) ? code : null;
    }
  } on FormatException {
    // Then there is none.
  }
  return null;
}
