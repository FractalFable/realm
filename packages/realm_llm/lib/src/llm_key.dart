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
          when isLlmSecret(secret) =>
        AnthropicLlm(client, model: model, key: secret),
      ServiceKey(
        name: 'openai',
        parts: [final address, final model, final secret],
      )
          when isLlmSecret(secret) =>
        switch (parseLlmServer(address)) {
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

/// Whether [secret] can be sent as a key: only printable ASCII, no spaces.
bool isLlmSecret(String secret) => RegExp(r'^[!-~]+$').hasMatch(secret);

/// Reads the address of a service, such as `api.example.com/v1`. Returns `null`
/// if it is none, or if the key and the conversation would go through a network
/// without TLS.
///
/// Without a scheme it has TLS, unless it [isTyped] by a person and on this
/// device, where programs rarely have it.
Uri? parseLlmServer(String address, {bool isTyped = false}) {
  final text = address.trim();
  final uri = Uri.tryParse(text.contains('://') ? text : '//$text');
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  final isHere = isThisDevice(uri);
  final server = uri.hasScheme
      ? uri
      : uri.replace(scheme: isTyped && isHere ? 'http' : 'https');
  return server.isScheme('https') || server.isScheme('http') && isHere
      ? server
      : null;
}

/// Whether what is sent to [server] stays on this device.
bool isThisDevice(Uri server) =>
    const ['localhost', '127.0.0.1', '::1'].contains(server.host);
