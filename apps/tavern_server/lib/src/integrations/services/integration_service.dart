import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_vault/realm_vault.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../integration_settings.dart';
import '../repositories/integration_repository.dart';

/// Keeps the venue's API keys for outside services. Only this decrypts them.
class IntegrationService(
  final IntegrationSettings _settings,
  final IntegrationRepository _keys, {

  /// Told when an admin has saved a key for a provider.
  final void Function(IntegrationProvider provider)? _onSaved,
}) {
  String? _venueId;

  /// What admins may know about each provider's key.
  Future<IntegrationListDto> list() async {
    final saved = {for (final key in await _keys.list()) key.provider: key};
    return IntegrationListDto(
      canSave: _settings.vault != null,
      integrations: [
        for (final provider in IntegrationProvider.values)
          await _describe(provider, saved[provider]),
      ],
    );
  }

  Future<IntegrationDto> _describe(
    IntegrationProvider provider,
    SavedKey? saved,
  ) async {
    if (_settings.fixedKeys[provider] case final key?) {
      return IntegrationDto(
        status: IntegrationKeyStatus(
          provider: provider,
          source: .environment,
          keyHint: _hint(key),
        ),
      );
    }
    if (saved == null) {
      return IntegrationDto(status: IntegrationKeyStatus(provider: provider));
    }
    return IntegrationDto(
      status: IntegrationKeyStatus(
        provider: provider,
        source: .encryptedVault,
        keyHint: saved.hint,
        updatedAt: saved.updatedAt,
      ),
      isUnreadable: await _open(saved) == null,
    );
  }

  /// The key to call [provider] with, or `null` if there is none that works.
  /// Never send it to an app or write it to a log.
  Future<String?> keyFor(IntegrationProvider provider) async {
    if (_settings.fixedKeys[provider] case final key?) {
      return key;
    }
    for (final saved in await _keys.list()) {
      if (saved.provider == provider) {
        return await _open(saved);
      }
    }
    return null;
  }

  /// Encrypts and saves the key in [request] for the admin [accountId].
  Future<ApiResult<void>> save(
    SaveIntegrationKeyRequest request, {
    required String accountId,
  }) async {
    final provider = request.provider;
    if (_settings.fixedKeys.containsKey(provider)) {
      return Err(_fixed);
    }
    final vault = _settings.vault;
    if (vault == null) {
      return Err(_noMasterKey);
    }
    final key = normalizeApiKey(request.key);
    if (key == null) {
      return Err(_invalidKey);
    }
    await _keys.save(
      provider,
      await vault.seal(await _label(provider), key),
      hint: _hint(key),
      accountId: accountId,
    );
    _onSaved?.call(provider);
    return const Ok(null);
  }

  /// Deletes the saved key of [provider] for the admin [accountId].
  Future<ApiResult<void>> delete(
    IntegrationProvider provider, {
    required String accountId,
  }) async {
    if (_settings.fixedKeys.containsKey(provider)) {
      return Err(_fixed);
    }
    return await _keys.delete(provider, accountId: accountId)
        ? const Ok(null)
        : Err(_notFound);
  }

  /// Encrypts every saved key with the newest master key, so that the operator
  /// can remove the older one. Returns the providers whose key does not open.
  Future<List<IntegrationProvider>> useNewestMasterKey() async {
    final unreadable = <IntegrationProvider>[];
    for (final saved in await _keys.list()) {
      final (:provider, :sealed, hint: _, updatedAt: _) = saved;
      final vault = _settings.vault;
      if (vault == null || await _open(saved) == null) {
        // A key in the settings is used instead, so nobody has to act.
        if (!_settings.fixedKeys.containsKey(provider)) {
          unreadable.add(provider);
        }
      } else if (vault.needsRewrap(sealed)) {
        await _keys.replaceSealed(
          provider,
          old: sealed,
          sealed: await vault.rewrap(await _label(provider), sealed),
        );
      }
    }
    return unreadable;
  }

  /// Of the last part alone if [key] has several, or a short secret would show
  /// because its account number makes the whole key long.
  static String? _hint(String key) =>
      maskedKeyHint(ServiceKey.tryParse(key)?.parts.last ?? key);

  Future<String?> _open(SavedKey saved) async {
    try {
      return await _settings.vault?.open(
        await _label(saved.provider),
        saved.sealed,
      );
    } on VaultException {
      return null;
    }
  }

  Future<SecretLabel> _label(IntegrationProvider provider) async => SecretLabel(
    owner: _venueId ??= await _keys.venueId(),
    provider: provider.name,
  );
}

final _fixed = ApiError(
  code: .conflict,
  message: 'The server settings already have a key for this.',
  fieldErrors: const {'provider': 'fixed'},
);
final _noMasterKey = ApiError(
  code: .conflict,
  message: 'The server has no master key, so it cannot save keys.',
  fieldErrors: const {'masterKey': 'missing'},
);
final _invalidKey = ApiError(
  code: .validationFailed,
  message: 'This is not a valid key.',
  fieldErrors: const {'key': 'invalid'},
);
final _notFound = ApiError(code: .notFound, message: 'There is no saved key.');
