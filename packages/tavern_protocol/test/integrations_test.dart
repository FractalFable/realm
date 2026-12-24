import 'dart:convert';

import 'package:realm_core/realm_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('the list survives JSON', () {
    final list = IntegrationListDto(
      canSave: true,
      integrations: [
        IntegrationDto(status: IntegrationKeyStatus(provider: .email)),
        IntegrationDto(
          status: IntegrationKeyStatus(
            provider: .payments,
            source: .encryptedVault,
            keyHint: '...a1b2',
            updatedAt: DateTime.utc(2030, 1, 2),
          ),
          isUnreadable: true,
        ),
      ],
    );
    final json = jsonDecode(jsonEncode(list)) as Map<String, Object?>;
    final decoded = IntegrationListDto.fromJson(json);
    expect(decoded, list);
    expect(decoded.hashCode, list.hashCode);
    expect(
      decoded,
      isNot(
        IntegrationListDto(canSave: false, integrations: list.integrations),
      ),
    );
  });

  test('requests survive JSON', () {
    const save = SaveIntegrationKeyRequest(provider: .sms, key: 'example');
    final decoded = SaveIntegrationKeyRequest.fromJson(save.toJson());
    expect((decoded.provider, decoded.key), (save.provider, 'example'));
    const delete = IntegrationRequest(.aiLlm);
    expect(
      IntegrationRequest.fromJson(delete.toJson()).provider,
      IntegrationProvider.aiLlm,
    );
  });

  test('no message holds the key', () {
    const save = SaveIntegrationKeyRequest(provider: .sms, key: 'example');
    expect('$save', isNot(contains('example')));
    expect(
      () => SaveIntegrationKeyRequest.fromJson(const {
        'provider': 'sms',
        'key': ['example'],
      }),
      throwsA(
        isA<ArgumentError>()
            .having((e) => e.name, 'name', 'key')
            .having((e) => '$e', 'text', isNot(contains('example'))),
      ),
    );
  });

  test('refuses an unknown provider', () {
    for (final provider in [null, 1, 'fax']) {
      expect(
        () => IntegrationRequest.fromJson({'provider': provider}),
        throwsArgumentError,
      );
    }
  });
}
