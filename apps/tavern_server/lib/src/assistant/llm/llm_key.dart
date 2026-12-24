import 'package:http/http.dart' as http;
import 'package:realm_core/realm_core.dart';

import 'anthropic_llm.dart';
import 'chat_completions_llm.dart';
import 'llm_provider.dart';

/// Reads a [ServiceKey] for a language model, or returns `null` for any other
/// key:
///
/// - `anthropic:<model>:<API key>`
/// - `openai:<server>:<model>:<API key>` for OpenAI and every service with the
///   same API. The server is an address such as `api.example.com/v1`. It needs
///   TLS, except on this machine.
LlmProvider? openLlm(String key, {required http.Client client}) =>
    switch (ServiceKey.tryParse(key)) {
      ServiceKey(name: 'anthropic', parts: [final model, final secret])
          when _isHeader(secret) =>
        AnthropicLlm(client, model: model, key: secret),
      ServiceKey(
        name: 'openai',
        parts: [final address, final model, final secret],
      )
          when _isHeader(secret) =>
        switch (_server(address)) {
          null => null,
          final server => ChatCompletionsLlm(
            client,
            server: server,
            model: model,
            key: secret,
          ),
        },
      _ => null,
    };

/// Whether [secret] can be sent. The parts of a [ServiceKey] can have any
/// character in them.
bool _isHeader(String secret) => RegExp(r'^[!-~]+$').hasMatch(secret);

Uri? _server(String address) {
  final uri = Uri.tryParse(address.contains('://') ? address : '//$address');
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  final server = uri.hasScheme ? uri : uri.replace(scheme: 'https');
  final isLocal = server.isScheme('http') && server.host == '127.0.0.1';
  return server.isScheme('https') || isLocal ? server : null;
}
