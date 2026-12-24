import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'llm_provider.dart';

/// Posts [body] to [url] and returns the JSON object in the answer. Throws only
/// an [LlmException].
Future<Map<String, Object?>> postToLlm(
  http.Client client,
  Uri url, {
  required Map<String, String> headers,
  required Map<String, Object?> body,
  required Duration timeout,
}) async {
  final request = http.Request('POST', url)
    // The key must not follow to another address.
    ..followRedirects = false
    ..headers.addAll({...headers, 'content-type': 'application/json'})
    ..body = jsonEncode(body);
  final http.Response response;
  try {
    response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(timeout);
  } on http.ClientException {
    throw LlmException(.unavailable, '${url.host} cannot be reached.');
  } on IOException {
    // Such as a certificate that is not valid, which http passes on as it is.
    throw LlmException(.unavailable, '${url.host} cannot be reached.');
  } on TimeoutException {
    throw LlmException(.unavailable, '${url.host} did not answer in time.');
  }
  // Without what the service said, which can quote the request.
  final reason = '${url.host} answered with ${response.statusCode}.';
  switch (response.statusCode) {
    case 200:
      try {
        if (jsonDecode(utf8.decode(response.bodyBytes))
            case final Map<String, Object?> json) {
          return json;
        }
      } on FormatException {
        // Explained below.
      }
      throw LlmException(.unavailable, '${url.host} sent no JSON object.');
    case 401 || 403:
      throw LlmException(.key, reason);
    case 402 || 429:
      throw LlmException(.limit, reason);
    case 408 || >= 500:
      throw LlmException(.unavailable, reason);
    default:
      throw LlmException(.request, reason);
  }
}
