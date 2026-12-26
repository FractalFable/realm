/// Sign-in for Tavern staff: the shared screens, with the names from their
/// profiles.
library;

import 'package:realm_auth_ui/realm_auth_ui.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

export 'package:realm_auth_ui/realm_auth_ui.dart';

/// Signs staff in through [api].
AuthRepository tavernAuthRepository(ApiClient api) => ApiAuthRepository(
  api,
  loadProfile: () async =>
      (await api.call(getMyProfile, const EmptyPayload())).map(
        (profile) => (accountId: profile.accountId, name: profile.displayName),
      ),
);
