import 'package:realm_core/realm_core.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_vault/realm_vault.dart';

/// What the operator set about API keys outside the database.
class const IntegrationSettings._(
  /// Encrypts the keys that admins enter. `null` without a master key.
  final KeyVault? vault,

  /// The keys that the operator set. They win over what admins entered.
  final Map<IntegrationProvider, String> fixedKeys,
) {
  /// Reads `REALM_MASTER_KEY`, and a variable such as `PAYMENTS_API_KEY` for
  /// each provider. Each can also be a file, as [readSecret] describes.
  ///
  /// Throws a [StateError] that names a variable with a bad value, but never
  /// quotes the value.
  factory IntegrationSettings.fromEnvironment(Map<String, String> environment) {
    final masterKeys = readSecret(environment, _masterKey);
    final fixedKeys = <IntegrationProvider, String>{};
    for (final provider in IntegrationProvider.values) {
      final name = _variable(provider);
      final text = readSecret(environment, name);
      if (text == null) {
        continue;
      }
      fixedKeys[provider] =
          normalizeApiKey(text) ??
          (throw StateError('$name is not a valid API key.'));
    }
    try {
      return IntegrationSettings._(
        masterKeys == null ? null : KeyVault(MasterKeys.parse(masterKeys)),
        Map.unmodifiable(fixedKeys),
      );
    } on FormatException catch (e) {
      throw StateError('$_masterKey: ${e.message}');
    }
  }

  static const _masterKey = 'REALM_MASTER_KEY';

  static String _variable(IntegrationProvider provider) => switch (provider) {
    .aiLlm => 'AI_LLM_API_KEY',
    .payments => 'PAYMENTS_API_KEY',
    .posFiscal => 'POS_FISCAL_API_KEY',
    .email => 'EMAIL_API_KEY',
    .sms => 'SMS_API_KEY',
  };
}
