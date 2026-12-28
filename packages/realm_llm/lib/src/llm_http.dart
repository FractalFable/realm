import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'llm_provider.dart';

/// Sends [body] to [url], or only asks for what is there without one, and
/// returns the JSON object in the answer. Throws only an [LlmException].
///
/// It gives up after [timeout], or once [cancelled] is done, and then also
/// ends the request, so that the service does not go on and charge for it.
Future<Map<String, Object?>> askLlm(
  http.Client client,
  Uri url, {
  required Map<String, String> headers,
  required Duration timeout,
  Map<String, Object?>? body,
  Future<void>? cancelled,
}) async {
  final over = Completer<void>();
  void end() {
    if (!over.isCompleted) {
      over.complete();
    }
  }

  // Not only the client's own word for it: while it connects, it may not listen.
  final stopped = Completer<Never>();
  void stop() {
    if (!stopped.isCompleted) {
      stopped.completeError(
        const LlmException(.cancelled, 'Nobody waits for it anymore.'),
      );
    }
    end();
  }

  stopped.future.ignore();
  unawaited(cancelled?.then((_) => stop(), onError: (_) => stop()));
  final request =
      http.AbortableRequest(
          body == null ? 'GET' : 'POST',
          url,
          abortTrigger: over.future,
        )
        // The key must not follow to another address.
        ..followRedirects = false
        ..headers.addAll(headers);
  if (body != null) {
    request
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode(body);
  }
  final http.Response response;
  try {
    response = await Future.any([
      client.send(request).then(http.Response.fromStream),
      stopped.future,
    ]).timeout(timeout);
  } on LlmException {
    rethrow;
  } on TimeoutException {
    end();
    throw LlmException(.unavailable, '${url.host} did not answer in time.');
  } on Exception {
    // Not only http's own, which passes on a certificate that is not valid as
    // it is. A browser says no more than that something went wrong.
    throw LlmException(.unreachable, '${url.host} cannot be reached.');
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

/// The ids in a list of models, which looks the same everywhere.
List<String> readLlmModels(Map<String, Object?> json) => switch (json['data']) {
  final List<Object?> models => List.unmodifiable([
    for (final model in models)
      if (model case {'id': final String id} when id.isNotEmpty) id,
  ]),
  _ => throw const LlmException(.unavailable, 'There is no list of models.'),
};
