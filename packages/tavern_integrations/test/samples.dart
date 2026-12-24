import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// A saved key.
final saved = IntegrationDto(
  status: IntegrationKeyStatus(
    provider: .payments,
    source: .encryptedVault,
    keyHint: '...a1b2',
    updatedAt: DateTime.utc(2029, 5, 6, 12),
  ),
);

/// A key that the operator set.
final fixed = IntegrationDto(
  status: IntegrationKeyStatus(
    provider: .email,
    source: .environment,
    keyHint: '...c3d4',
  ),
);

/// A key from before the master key was lost.
final unreadable = IntegrationDto(
  status: IntegrationKeyStatus(
    provider: .sms,
    source: .encryptedVault,
    updatedAt: DateTime.utc(2028, 3, 4, 12),
  ),
  isUnreadable: true,
);

final offline = ApiError(code: .networkError, message: 'Offline.');
final notConfirmed = ApiError(code: .forbidden, message: 'Confirm first.');
