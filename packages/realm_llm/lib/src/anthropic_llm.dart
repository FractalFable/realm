import 'package:http/http.dart' as http;

import 'llm_http.dart';
import 'llm_provider.dart';

/// Talks to Claude through Anthropic's Messages API.
class AnthropicLlm(
  final http.Client _http, {
  required final String _model,
  required final String _key,

  /// Whether this runs in a browser. The service then wants to hear that the
  /// key belongs to the person who sits there.
  final bool _isBrowser = false,
  final Duration _timeout = const Duration(seconds: 60),
}) implements LlmProvider {
  static final _server = Uri.https('api.anthropic.com', '/v1/');

  static Map<String, String> _headers(String key, {required bool isBrowser}) =>
      {
        'x-api-key': key,
        'anthropic-version': '2026-10-21',
        if (isBrowser) 'anthropic-dangerous-direct-browser-access': 'true',
      };

  /// The ids of the models that [key] can use, newest first. Throws only an
  /// [LlmException].
  static Future<List<String>> models(
    http.Client client, {
    required String key,
    bool isBrowser = false,
    Duration timeout = const Duration(seconds: 20),
  }) async => readLlmModels(
    await askLlm(
      client,
      _server.resolve('models').replace(queryParameters: {'limit': '1000'}),
      headers: _headers(key, isBrowser: isBrowser),
      timeout: timeout,
    ),
  );

  /// Room for thinking too, which comes before the answer.
  static const _maxTokens = 16000;

  @override
  Future<LlmTurn> next(LlmRequest request) async {
    final json = await askLlm(
      _http,
      _server.resolve('messages'),
      headers: _headers(_key, isBrowser: _isBrowser),
      timeout: _timeout,
      cancelled: request.cancelled,
      body: {
        'model': _model,
        'max_tokens': _maxTokens,
        // Each turn repeats all before it, which costs far less this way.
        'cache_control': const {'type': 'ephemeral'},
        'system': request.instructions,
        'tools': [
          for (final tool in request.tools)
            {
              'name': tool.name,
              'description': tool.description,
              'input_schema': tool.inputSchema,
            },
        ],
        'messages': [for (final message in request.messages) _encode(message)],
      },
    );
    final stop = json['stop_reason'];
    if (stop == 'refusal') {
      throw const LlmException(.declined, 'The model declined.');
    }
    final content = json['content'];
    // At any other stop, the turn is cut short and its calls must not run.
    if (content is! List<Object?> ||
        !const ['end_turn', 'stop_sequence', 'tool_use'].contains(stop)) {
      throw const LlmException(.unavailable, 'The turn is not complete.');
    }
    final calls = [
      for (final block in content)
        if (block case {'type': 'tool_use'}) _call(block),
    ];
    // Without a result for each call, the service refuses the next turn.
    if ((stop == 'tool_use') != calls.isNotEmpty) {
      throw const LlmException(.unavailable, 'The turn has other calls.');
    }
    return LlmTurn(
      text: [
        for (final block in content)
          if (block case {'type': 'text', 'text': final String text}) text,
      ].join(),
      calls: calls,
      raw: content,
    );
  }

  static LlmToolCall _call(Map<Object?, Object?> block) => switch (block) {
    {'id': final String id, 'name': final String name} => LlmToolCall(
      id: id,
      name: name,
      input: switch (block['input']) {
        final Map<String, Object?> input => input,
        _ => null,
      },
    ),
    _ => throw const LlmException(.unavailable, 'A tool call is not valid.'),
  };

  static Map<String, Object?> _encode(LlmMessage message) => switch (message) {
    LlmQuestion(:final text) => {'role': 'user', 'content': text},
    LlmAnswer(:final text) => {'role': 'assistant', 'content': text},
    LlmTurn(:final raw) => {'role': 'assistant', 'content': raw},
    LlmToolResults(:final results) => {
      'role': 'user',
      'content': [
        for (final result in results)
          {
            'type': 'tool_result',
            'tool_use_id': result.callId,
            'content': result.text,
            if (result.isError) 'is_error': true,
          },
      ],
    },
  };
}
