import 'dart:convert';

import 'package:grimoire_core/grimoire_core.dart';
import 'package:meta/meta.dart';
import 'package:realm_llm/realm_llm.dart';

/// Who runs the model.
enum AiProvider {
  /// A program on this device.
  thisDevice,

  /// Anthropic, with Claude.
  anthropic,

  /// OpenAI.
  openAi,

  /// Any other service with OpenAI's Chat Completions API.
  other,
}

/// A service, and what it takes to use it.
@immutable
class const AiAccess({
  required final AiProvider provider,

  /// The address of the service. `null` where it is always the same.
  final Uri? server,

  /// The person's own key, or `null` if the service wants none.
  final String? key,

  /// Whether the person says that nobody else runs the service.
  final bool isOwn = false,
}) {
  /// The name of the service for the person.
  String get name => switch (provider) {
    .thisDevice => 'the model on this device',
    .anthropic => 'Anthropic',
    .openAi => 'OpenAI',
    .other => server!.host,
  };

  /// Whether both would send to the same place, so that a key for one is also
  /// for the other.
  bool isSamePlaceAs(AiAccess other) =>
      other.provider == provider && other.server == server;

  @override
  bool operator ==(Object other) =>
      other is AiAccess &&
      isSamePlaceAs(other) &&
      other.key == key &&
      other.isOwn == isOwn;

  @override
  int get hashCode => Object.hash(provider, server, key, isOwn);

  /// Without the key.
  @override
  String toString() => 'AiAccess(${provider.name})';
}

/// The model that answers.
@immutable
class const AiChoice(final AiAccess access, final String model) {
  /// Reads what [encode] wrote, or returns `null` if it cannot be used.
  static AiChoice? tryDecode(String text) {
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      final provider = AiProvider.values.byName(json['provider']! as String);
      final server = switch (json['server']) {
        final String address => parseLlmServer(address),
        _ => null,
      };
      final needsServer = provider == .thisDevice || provider == .other;
      final key = json['key'] as String?;
      // Without a key for these two, there is nobody to ask.
      if (needsServer != (server != null) || !needsServer && key == null) {
        return null;
      }
      return AiChoice(
        AiAccess(
          provider: provider,
          server: server,
          key: key,
          isOwn: json['isOwn'] == true,
        ),
        json['model']! as String,
      );
      // An older or newer version of the app may have written it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  /// One text with everything, the key too.
  String encode() => jsonEncode({
    'provider': access.provider.name,
    'server': ?access.server?.toString(),
    'key': ?access.key,
    'isOwn': access.isOwn,
    'model': model,
  });

  /// What the model may read.
  ///
  /// Ollama also has models that only look as if they were on this device: it
  /// passes the conversation on to its own cloud. Their names end that way.
  AiTrustTier get trustTier {
    final isHere = switch (access) {
      AiAccess(provider: .thisDevice, :final server?) => isThisDevice(server),
      AiAccess(provider: .other, :final isOwn) => isOwn,
      _ => false,
    };
    return isHere && !model.toLowerCase().endsWith('cloud')
        ? .strictLocal
        : .optInByokCloud;
  }

  /// Who gets the notes, for the person.
  String get reader =>
      access.provider == .thisDevice && trustTier == .optInByokCloud
      ? 'the cloud behind $model'
      : access.name;

  @override
  bool operator ==(Object other) =>
      other is AiChoice && other.access == access && other.model == model;

  @override
  int get hashCode => Object.hash(access, model);

  @override
  String toString() => 'AiChoice($access, $model)';
}
