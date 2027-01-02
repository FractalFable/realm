import 'dart:convert';
import 'dart:typed_data';

import 'package:relic/relic.dart';

/// Builds a `200 OK` JSON [Response] with `application/json` content type.
Response jsonOk(Object? payload, {Headers? headers}) => Response.ok(
  body: Body.fromString(jsonEncode(payload), mimeType: MimeType.json),
  headers: headers,
);

/// The text of [payload] as [jsonOk] sends it.
Uint8List jsonBytes(Object? payload) =>
    Uint8List.fromList(JsonUtf8Encoder().convert(payload));

/// Like [jsonOk], for a payload that is already in [jsonBytes].
Response jsonBytesOk(Uint8List bytes, {Headers? headers}) => Response.ok(
  body: Body.fromData(bytes, mimeType: MimeType.json, encoding: utf8),
  headers: headers,
);

/// Builds a structured JSON error [Response] with the given HTTP [statusCode],
/// machine-readable [code], and human-readable [message].
Response jsonError(
  int statusCode,
  String code,
  String message, {
  Headers? headers,
}) => Response(
  statusCode,
  body: Body.fromString(
    jsonEncode({'code': code, 'message': message}),
    mimeType: MimeType.json,
  ),
  headers: headers,
);
