import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

const _anthropic = 'anthropic:example-model:secret-key';
const _openAi = 'openai:llm.example.com%2Fv1:example-model:secret-key';

const _request = LlmRequest(
  instructions: 'Be brief.',
  messages: [
    LlmQuestion('Hello'),
    LlmAnswer('Hi!'),
    LlmQuestion('What is sold out?'),
  ],
  tools: [
    LlmTool(
      name: 'look',
      description: 'Looks.',
      inputSchema: {'type': 'object'},
    ),
  ],
);

Matcher _fails(LlmProblem problem) => throwsA(
  isA<LlmException>()
      .having((e) => e.problem, 'problem', problem)
      .having((e) => '$e', 'text', isNot(contains('secret'))),
);

void main() {
  late List<http.BaseRequest> requests;
  late List<Map<String, Object?>> bodies;
  setUp(() {
    requests = [];
    bodies = [];
  });

  LlmProvider open(String key, Object? answer, [int status = 200]) => openLlm(
    key,
    client: MockClient((request) async {
      requests.add(request);
      bodies.add(jsonDecode(request.body) as Map<String, Object?>);
      return http.Response(
        answer is String ? answer : jsonEncode(answer),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }),
  )!;

  test('reads only keys for a language model', () {
    final client = MockClient((_) async => http.Response('', 500));
    LlmProvider? read(String key) => openLlm(key, client: client);
    expect(read(_anthropic), isA<AnthropicLlm>());
    expect(read(_openAi), isA<ChatCompletionsLlm>());
    expect(
      read('openai:http%3A%2F%2F127.0.0.1%3A11434%2Fv1:m:k'),
      isA<ChatCompletionsLlm>(),
    );
    for (final key in [
      'secret-key',
      'anthropic:secret-key',
      'anthropic:model:two%0Alines',
      'openai:model:secret-key',
      'openai:http%3A%2F%2Fllm.example.com:m:k', // Without TLS.
      'openai:ftp%3A%2F%2Fllm.example.com:m:k',
      'openai:user%3Apass%40llm.example.com:m:k',
      'openai:llm.example.com%3Fa=b:m:k',
      'openai:%2Fv1:m:k',
      'besteron:1:2:3',
    ]) {
      expect(read(key), isNull, reason: key);
    }
  });

  group('Anthropic', () {
    final turn = {
      'stop_reason': 'tool_use',
      'content': [
        {'type': 'thinking', 'thinking': '', 'signature': 'abc'},
        {'type': 'text', 'text': 'Let me see.'},
        {
          'type': 'tool_use',
          'id': 'call-1',
          'name': 'look',
          'input': {'at': 'menu'},
        },
      ],
    };

    test('sends the conversation, and reads a call', () async {
      final answer = await open(_anthropic, turn).next(_request);
      expect(answer.text, 'Let me see.');
      expect(answer.calls.single.id, 'call-1');
      expect(answer.calls.single.name, 'look');
      expect(answer.calls.single.input, {'at': 'menu'});

      expect('${requests.single.url}', 'https://api.anthropic.com/v1/messages');
      expect(requests.single.headers['x-api-key'], 'secret-key');
      expect(requests.single.headers['anthropic-version'], '2026-10-21');
      expect(requests.single.followRedirects, isFalse);
      expect(bodies.single['model'], 'example-model');
      expect(bodies.single['system'], 'Be brief.');
      expect(bodies.single['messages'], [
        {'role': 'user', 'content': 'Hello'},
        {'role': 'assistant', 'content': 'Hi!'},
        {'role': 'user', 'content': 'What is sold out?'},
      ]);
    });

    test('gives the whole turn back with the results', () async {
      final llm = open(_anthropic, turn);
      final answer = await llm.next(_request);
      await llm.next(
        LlmRequest(
          instructions: '',
          tools: const [],
          messages: [
            answer,
            const LlmToolResults([
              LlmToolResult('call-1', 'Nothing.'),
              LlmToolResult('call-2', 'No.', isError: true),
            ]),
          ],
        ),
      );
      expect(bodies.last['messages'], [
        {'role': 'assistant', 'content': turn['content']},
        {
          'role': 'user',
          'content': [
            {
              'type': 'tool_result',
              'tool_use_id': 'call-1',
              'content': 'Nothing.',
            },
            {
              'type': 'tool_result',
              'tool_use_id': 'call-2',
              'content': 'No.',
              'is_error': true,
            },
          ],
        },
      ]);
    });

    test('never runs what is cut short', () async {
      for (final (stop, problem) in [
        ('max_tokens', LlmProblem.unavailable),
        ('something_new', LlmProblem.unavailable),
        ('refusal', LlmProblem.declined),
      ]) {
        await expectLater(
          open(_anthropic, {...turn, 'stop_reason': stop}).next(_request),
          _fails(problem),
          reason: stop,
        );
      }
    });

    test('refuses calls that nobody could answer', () async {
      for (final content in [
        <Object?>[],
        [
          {'type': 'tool_use', 'name': 'look', 'input': <String, Object?>{}},
        ],
      ]) {
        await expectLater(
          open(_anthropic, {
            'stop_reason': 'tool_use',
            'content': content,
          }).next(_request),
          _fails(.unavailable),
        );
      }
    });
  });

  group('Chat Completions', () {
    Map<String, Object?> answer(
      Map<String, Object?> message, [
      String finish = 'stop',
    ]) => {
      'choices': [
        {'message': message, 'finish_reason': finish},
      ],
    };
    Map<String, Object?> calling(Object? arguments) => {
      'role': 'assistant',
      'content': null,
      'tool_calls': [
        {
          'id': 'call-1',
          'type': 'function',
          'function': {'name': 'look', 'arguments': arguments},
        },
      ],
    };

    test('sends the conversation, and reads an answer', () async {
      final turn = await open(
        _openAi,
        answer({'role': 'assistant', 'content': 'Čaj.'}),
      ).next(_request);
      expect(turn.text, 'Čaj.');
      expect(turn.calls, isEmpty);
      expect(
        '${requests.single.url}',
        'https://llm.example.com/v1/chat/completions',
      );
      expect(requests.single.headers['authorization'], 'Bearer secret-key');
      expect(bodies.single['messages'], [
        {'role': 'system', 'content': 'Be brief.'},
        {'role': 'user', 'content': 'Hello'},
        {'role': 'assistant', 'content': 'Hi!'},
        {'role': 'user', 'content': 'What is sold out?'},
      ]);
    });

    test('reads a call, and gives it back with the result', () async {
      final message = calling('{"at": "menu"}');
      final llm = open(_openAi, answer(message, 'tool_calls'));
      final turn = await llm.next(_request);
      expect(turn.text, '');
      expect(turn.calls.single.input, {'at': 'menu'});
      await llm.next(
        LlmRequest(
          instructions: '',
          tools: const [],
          messages: [
            turn,
            const LlmToolResults([
              LlmToolResult('call-1', 'Nothing.'),
              LlmToolResult('call-2', 'No.', isError: true),
            ]),
          ],
        ),
      );
      expect(bodies.first['tools'], hasLength(1));
      expect(bodies.last, isNot(contains('tools')));
      expect((bodies.last['messages']! as List<Object?>).skip(1), [
        message,
        {'role': 'tool', 'tool_call_id': 'call-1', 'content': 'Nothing.'},
        {'role': 'tool', 'tool_call_id': 'call-2', 'content': 'Error: No.'},
      ]);
    });

    test('marks input that is not a JSON object', () async {
      for (final arguments in ['{"at": ', '[]', null]) {
        final turn = await open(
          _openAi,
          answer(calling(arguments), 'tool_calls'),
        ).next(_request);
        expect(turn.calls.single.input, isNull, reason: '$arguments');
      }
    });

    test('never runs what is cut short', () async {
      for (final (body, problem) in [
        (answer(calling('{}'), 'length'), LlmProblem.unavailable),
        (answer(calling('{}'), 'error'), LlmProblem.unavailable),
        (answer({'content': ''}, 'tool_calls'), LlmProblem.unavailable),
        (
          {
            'choices': [
              {'message': calling('{}'), 'finish_reason': null},
            ],
          },
          LlmProblem.unavailable,
        ),
        (answer(calling('{}'), 'content_filter'), LlmProblem.declined),
        (answer({'refusal': 'No.'}), LlmProblem.declined),
        ({'choices': <Object?>[]}, LlmProblem.unavailable),
        (
          answer({
            'tool_calls': [
              {'id': 'call-1'},
            ],
          }),
          LlmProblem.unavailable,
        ),
      ]) {
        await expectLater(
          open(_openAi, body).next(_request),
          _fails(problem),
          reason: '$body',
        );
      }
    });
  });

  test('sorts what goes wrong, and never quotes the key', () async {
    for (final key in [_anthropic, _openAi]) {
      for (final (status, problem) in [
        (400, LlmProblem.request),
        (302, LlmProblem.request),
        (404, LlmProblem.request),
        (401, LlmProblem.key),
        (403, LlmProblem.key),
        (402, LlmProblem.limit),
        (429, LlmProblem.limit),
        (500, LlmProblem.unavailable),
        (529, LlmProblem.unavailable),
      ]) {
        await expectLater(
          open(key, 'secret-key', status).next(_request),
          _fails(problem),
          reason: '$status',
        );
      }
      await expectLater(
        open(key, '<html>').next(_request),
        _fails(.unavailable),
      );
      await expectLater(
        openLlm(
          key,
          client: MockClient(
            (_) async => throw http.ClientException('secret-key'),
          ),
        )!.next(_request),
        _fails(.unavailable),
      );
    }
  });

  test('does not wait forever', () async {
    final llm = AnthropicLlm(
      MockClient((_) => Completer<http.Response>().future),
      model: 'example-model',
      key: 'secret-key',
      timeout: const Duration(milliseconds: 10),
    );
    await expectLater(llm.next(_request), _fails(.unavailable));
  });
}
