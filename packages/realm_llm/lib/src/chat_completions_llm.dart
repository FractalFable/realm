import 'dart:convert';

import 'package:http/http.dart' as http;

import 'llm_http.dart';
import 'llm_provider.dart';

/// Talks to a service with OpenAI's Chat Completions API. Many others have the
/// same one, and so do programs that run a model on somebody's own computer.
class ChatCompletionsLlm(
  final http.Client _http, {

  /// The address before `/chat/completions`.
  required final Uri _server,
  required final String _model,

  /// `null` for a program that wants none.
  required final String? _key,
  final Duration _timeout = const Duration(seconds: 60),
}) implements LlmProvider {
  static Uri _at(Uri server, List<String> path) => server.replace(
    pathSegments: [
      ...server.pathSegments.where((segment) => segment.isNotEmpty),
      ...path,
    ],
  );

  static Map<String, String> _headers(String? key) => {
    if (key != null) 'authorization': 'Bearer $key',
  };

  /// The ids of the models at [server]. Not all of them can hold a
  /// conversation, and nothing says which. Throws only an [LlmException].
  static Future<List<String>> models(
    http.Client client, {
    required Uri server,
    required String? key,
    Duration timeout = const Duration(seconds: 20),
  }) async => readLlmModels(
    await askLlm(
      client,
      _at(server, const ['models']),
      headers: _headers(key),
      timeout: timeout,
    ),
  );

  @override
  Future<LlmTurn> next(LlmRequest request) async {
    final json = await askLlm(
      _http,
      _at(_server, const ['chat', 'completions']),
      headers: _headers(_key),
      timeout: _timeout,
      cancelled: request.cancelled,
      body: {
        'model': _model,
        // Services refuse an empty list.
        if (request.tools.isNotEmpty)
          'tools': [
            for (final tool in request.tools)
              {
                'type': 'function',
                'function': {
                  'name': tool.name,
                  'description': tool.description,
                  'parameters': tool.inputSchema,
                },
              },
          ],
        'messages': [
          {'role': 'system', 'content': request.instructions},
          for (final message in request.messages) ..._encode(message),
        ],
      },
    );
    if (json case {
      'choices': [
        {
          'message': final Map<String, Object?> message,
          'finish_reason': final Object? finish,
        },
        ...,
      ],
    }) {
      if (finish == 'content_filter' || message['refusal'] is String) {
        throw const LlmException(.declined, 'The model declined.');
      }
      // At any other reason, or none, the turn may be cut short and its calls
      // must not run. Some services say `stop` when there are calls.
      final calls = _calls(message['tool_calls']);
      if (finish == 'stop' || (finish == 'tool_calls' && calls.isNotEmpty)) {
        return LlmTurn(
          text: switch (message['content']) {
            final String text => text,
            _ => '',
          },
          calls: calls,
          raw: message,
        );
      }
    }
    throw const LlmException(.unavailable, 'The turn is not complete.');
  }

  static List<LlmToolCall> _calls(Object? calls) => [
    if (calls is List<Object?>)
      for (final call in calls)
        if (call case {
          'id': final String id,
          'function': {'name': final String name, 'arguments': final arguments},
        })
          LlmToolCall(id: id, name: name, input: _input(arguments))
        else
          // Without a result for each call, the service refuses the next turn.
          throw const LlmException(.unavailable, 'A tool call is not valid.'),
  ];

  /// The input is JSON in a text, which the model wrote and can get wrong.
  static Map<String, Object?>? _input(Object? arguments) {
    try {
      return switch (arguments is String ? jsonDecode(arguments) : null) {
        final Map<String, Object?> input => input,
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  static Iterable<Map<String, Object?>> _encode(LlmMessage message) =>
      switch (message) {
        LlmQuestion(:final text) => [
          {'role': 'user', 'content': text},
        ],
        LlmAnswer(:final text) => [
          {'role': 'assistant', 'content': text},
        ],
        LlmTurn(:final raw) => [raw as Map<String, Object?>],
        // There is no field for errors, so the text says it.
        LlmToolResults(:final results) => [
          for (final result in results)
            {
              'role': 'tool',
              'tool_call_id': result.callId,
              'content': result.isError ? 'Error: ${result.text}' : result.text,
            },
        ],
      };
}
