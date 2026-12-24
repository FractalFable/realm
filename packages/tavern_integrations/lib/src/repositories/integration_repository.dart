import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Manages the venue's API keys. The server lets only admins do this, and only
/// after they have confirmed their password. It never gives a key back.
abstract interface class IntegrationRepository {
  /// Fetches which services have a key.
  Future<ApiResult<IntegrationListDto>> fetch();

  /// Saves a key instead of the one before.
  Future<ApiResult<EmptyPayload>> save(SaveIntegrationKeyRequest request);

  /// Deletes the key of [provider].
  Future<ApiResult<EmptyPayload>> delete(IntegrationProvider provider);
}

/// Talks to the Tavern server.
final class ApiIntegrationRepository implements IntegrationRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiIntegrationRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<IntegrationListDto>> fetch() =>
      _api.call(getIntegrations, const EmptyPayload());

  @override
  Future<ApiResult<EmptyPayload>> save(SaveIntegrationKeyRequest request) =>
      _api.call(saveIntegrationKey, request);

  @override
  Future<ApiResult<EmptyPayload>> delete(IntegrationProvider provider) =>
      _api.call(deleteIntegrationKey, IntegrationRequest(provider));
}

/// Keeps in memory which services have a key. For tests and previews.
final class FakeIntegrationRepository implements IntegrationRepository {
  /// Creates a fake where the services in [entries] have a key.
  FakeIntegrationRepository([
    List<IntegrationDto> entries = const [],
    this.canSave = true,
  ]) : _entries = {for (final entry in entries) entry.status.provider: entry};

  final Map<IntegrationProvider, IntegrationDto> _entries;

  /// Whether the server has a master key.
  bool canSave;

  /// The last key that was saved.
  String? lastKey;

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  Future<ApiResult<T>> _answer<T>(ApiResult<T> Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? run() : Err(error);
  }

  @override
  Future<ApiResult<IntegrationListDto>> fetch() => _answer(
    () => Ok(
      IntegrationListDto(
        canSave: canSave,
        integrations: [
          for (final provider in IntegrationProvider.values)
            _entries[provider] ??
                IntegrationDto(
                  status: IntegrationKeyStatus(provider: provider),
                ),
        ],
      ),
    ),
  );

  @override
  Future<ApiResult<EmptyPayload>> save(SaveIntegrationKeyRequest request) =>
      _answer(() {
        final key = normalizeApiKey(request.key)!;
        lastKey = key;
        final secret = ServiceKey.tryParse(key)?.parts.last ?? key;
        _entries[request.provider] = IntegrationDto(
          status: IntegrationKeyStatus(
            provider: request.provider,
            source: .encryptedVault,
            keyHint: secret.length < 16
                ? null
                : '...${secret.substring(secret.length - 4)}',
            updatedAt: DateTime.utc(2030, 1, 2, 12),
          ),
        );
        return const Ok(EmptyPayload());
      });

  @override
  Future<ApiResult<EmptyPayload>> delete(IntegrationProvider provider) =>
      _answer(
        () => _entries.remove(provider) == null
            ? Err(ApiError(code: .notFound, message: 'No saved key.'))
            : const Ok(EmptyPayload()),
      );
}
