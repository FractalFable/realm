import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:grimoire_core/grimoire_core.dart';
import 'package:http/http.dart' as http;
import 'package:realm_llm/realm_llm.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'ai_choice.dart';

/// Keeps which model answers, and talks to it.
abstract interface class AiRepository {
  /// What the person chose on this device, or `null`.
  Future<AiChoice?> load();

  /// Keeps [choice]. Returns whether it is still there after the page closes.
  Future<bool> save(AiChoice choice);

  /// Forgets the choice, with its key.
  void forget();

  /// The models that can be chosen.
  Future<Result<List<String>, LlmProblem>> models(AiAccess access);

  /// What the model says to [request].
  Future<Result<String, LlmProblem>> ask(AiChoice choice, LlmRequest request);
}

/// Goes straight from this device to the service. Grimoire's server never gets
/// a question, a note, or the key: it could read them.
class DirectAiRepository(final PrivateSettings _settings, {http.Client? client})
    implements AiRepository {
  final http.Client _client = client ?? http.Client();

  static const _name = 'ai';
  static final _openAi = Uri.https('api.openai.com', '/v1');

  /// Of OpenAI's many models, those that hold no conversation in text.
  static final _isNoChat = RegExp(
    'embedding|whisper|tts|dall-e|image|moderation|realtime|audio|transcribe|'
    'sora|babbage|davinci',
  );

  @override
  Future<AiChoice?> load() async => switch (await _settings.read(_name)) {
    null => null,
    final text => AiChoice.tryDecode(text),
  };

  @override
  Future<bool> save(AiChoice choice) => _settings.write(_name, choice.encode());

  @override
  void forget() => _settings.remove(_name);

  @override
  Future<Result<List<String>, LlmProblem>> models(AiAccess access) =>
      _try(() async {
        switch (access) {
          case AiAccess(provider: .anthropic, :final key?):
            return await AnthropicLlm.models(
              _client,
              key: key,
              isBrowser: kIsWeb,
            );
          case AiAccess(:final provider, :final key):
            final models = await ChatCompletionsLlm.models(
              _client,
              server: access.server ?? _openAi,
              key: key,
            );
            return [
              for (final model in models)
                if (provider != .openAi || !_isNoChat.hasMatch(model)) model,
            ]..sort();
        }
      });

  @override
  Future<Result<String, LlmProblem>> ask(AiChoice choice, LlmRequest request) =>
      _try(() async {
        final AiChoice(:access, :model, :trustTier) = choice;
        // A model on somebody's own computer can be slow, and costs nothing.
        final timeout = Duration(minutes: trustTier == .strictLocal ? 10 : 3);
        final llm = switch (access) {
          AiAccess(provider: .anthropic, :final key?) => AnthropicLlm(
            _client,
            model: model,
            key: key,
            isBrowser: kIsWeb,
            timeout: timeout,
          ),
          _ => ChatCompletionsLlm(
            _client,
            server: access.server ?? _openAi,
            model: model,
            key: access.key,
            timeout: timeout,
          ),
        };
        final text = (await llm.next(request)).text.replaceFirst(_thoughts, '');
        return text.trim().isEmpty
            ? throw const LlmException(.unavailable, 'The answer is empty.')
            : text.trim();
      });

  /// Some programs leave what the model thought in front of the answer.
  static final _thoughts = RegExp(r'^\s*<think>.*?</think>', dotAll: true);

  static Future<Result<T, LlmProblem>> _try<T>(Future<T> Function() run) async {
    try {
      return Ok(await run());
    } on LlmException catch (e) {
      return Err(e.problem);
    }
  }
}

/// Answers without a service. For tests and previews.
class FakeAiRepository({
  var AiChoice? choice,
  final List<String> modelIds = const ['example-model', 'other-model'],
}) implements AiRepository {
  /// Whether [save] says that the choice outlives the page.
  bool keeps = true;

  /// The next answers, first one first: a text, or a problem. Without one, the
  /// model repeats the question.
  final List<Result<String, LlmProblem>> answers = [];

  /// Why [models] fails, if it does.
  LlmProblem? modelsProblem;

  /// What every answer waits for.
  Future<void>? delay;

  /// Everything that was sent.
  final List<LlmRequest> requests = [];

  /// Every service that was asked for its models.
  final List<AiAccess> asked = [];

  @override
  Future<AiChoice?> load() async => choice;

  @override
  Future<bool> save(AiChoice choice) async {
    this.choice = choice;
    return keeps;
  }

  @override
  void forget() => choice = null;

  @override
  Future<Result<List<String>, LlmProblem>> models(AiAccess access) async {
    asked.add(access);
    await delay;
    return switch (modelsProblem) {
      null => Ok(modelIds),
      final problem => Err(problem),
    };
  }

  @override
  Future<Result<String, LlmProblem>> ask(
    AiChoice choice,
    LlmRequest request,
  ) async {
    requests.add(request);
    await delay;
    return answers.isEmpty
        ? Ok((request.messages.last as LlmQuestion).text)
        : answers.removeAt(0);
  }
}
