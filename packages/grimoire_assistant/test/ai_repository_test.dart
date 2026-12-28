import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_assistant/grimoire_assistant.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:realm_llm/realm_llm.dart';

import 'samples.dart';

const _question = LlmRequest(
  instructions: 'Be brief.',
  messages: [LlmQuestion('Tomatoes?')],
);

void main() {
  late List<Request> requests;
  DirectAiRepository open(Object? answer, {int status = 200}) {
    requests = [];
    return DirectAiRepository(
      InMemoryPrivateSettings(),
      client: MockClient((request) async {
        requests.add(request);
        return Response(
          jsonEncode(answer),
          status,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
  }

  Map<String, Object?> chat(String text) => {
    'choices': [
      {
        'finish_reason': 'stop',
        'message': {'role': 'assistant', 'content': text},
      },
    ],
  };

  test('asks the program on this device without a key', () async {
    final ai = open(chat('<think>Hm, plants.</think>\nIn May.'));
    expect((await ai.ask(local, _question)).valueOrNull, 'In May.');
    final request = requests.single;
    expect(request.url.host, 'localhost');
    expect(request.url.path, '/v1/chat/completions');
    expect(request.headers.keys, isNot(contains('authorization')));
  });

  test('a key goes only to its own service', () async {
    final ai = open(chat('In May.'));
    await ai.ask(cloud, _question);
    expect(requests.single.url.host, 'api.openai.com');
    expect(requests.single.headers['authorization'], 'Bearer sk-example');

    final claude = open(const {
      'stop_reason': 'end_turn',
      'content': [
        {'type': 'text', 'text': 'In May.'},
      ],
    });
    final answer = await claude.ask(
      const AiChoice(AiAccess(provider: .anthropic, key: 'k'), 'm'),
      _question,
    );
    expect(answer.valueOrNull, 'In May.');
    expect(requests.single.url.host, 'api.anthropic.com');
    expect(requests.single.headers['x-api-key'], 'k');
  });

  test('says why there is no answer', () async {
    final refused = await open(const {}, status: 401).ask(cloud, _question);
    expect(refused.errorOrNull, LlmProblem.key);
    final empty = await open(chat('<think>Hm.</think>')).ask(local, _question);
    expect(empty.errorOrNull, LlmProblem.unavailable);
  });

  test('offers only models that can hold a conversation', () async {
    final ai = open(const {
      'data': [
        {'id': 'z-chat'},
        {'id': 'text-embedding-3'},
        {'id': 'a-chat'},
      ],
    });
    expect((await ai.models(cloud.access)).valueOrNull, ['a-chat', 'z-chat']);
    expect((await ai.models(local.access)).valueOrNull, hasLength(3));
  });

  group('AiChoice', () {
    AiChoice other(String host, {required bool isOwn}) => AiChoice(
      AiAccess(provider: .other, server: Uri.https(host, '/v1'), isOwn: isOwn),
      'm',
    );

    test('is the same after it was kept, and forgotten when asked', () async {
      final ai = open(null);
      for (final choice in [
        local,
        cloud,
        other('ai.example.com', isOwn: true),
      ]) {
        await ai.save(choice);
        expect(await ai.load(), choice);
      }
      ai.forget();
      expect(await ai.load(), isNull);
      expect('$cloud', isNot(contains('sk-example')));
    });

    test('is not read without what it takes to use it', () {
      for (final text in [
        '',
        '{}',
        '{"provider":"new","model":"m"}',
        '{"provider":"openAi","model":"m"}',
        '{"provider":"anthropic","model":"m"}',
        '{"provider":"other","model":"m"}',
        '{"provider":"other","model":"m","server":"http://ai.example.com"}',
        '{"provider":"openAi","key":"k","model":"m","server":"https://x.com"}',
      ]) {
        expect(AiChoice.tryDecode(text), isNull, reason: text);
      }
    });

    test('knows whose hardware it is', () {
      expect(local.trustTier, AiTrustTier.strictLocal);
      expect(cloud.trustTier, AiTrustTier.optInByokCloud);
      expect(
        other('ai.example.com', isOwn: true).trustTier,
        AiTrustTier.strictLocal,
      );
      expect(
        other('ai.example.com', isOwn: false).trustTier,
        AiTrustTier.optInByokCloud,
      );
      for (final model in ['big-model:cloud', 'big-model:120b-cloud']) {
        final passedOn = AiChoice(local.access, model);
        expect(passedOn.trustTier, AiTrustTier.optInByokCloud);
        expect(passedOn.reader, contains('cloud'));
      }
    });
  });
}
