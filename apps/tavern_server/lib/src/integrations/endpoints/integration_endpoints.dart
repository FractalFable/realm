import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/integration_service.dart';

/// Registers the routes for API keys, all for admins who have confirmed their
/// password.
void registerIntegrationEndpoints(
  RelicApp app,
  IntegrationService integrations,
  AuthService auth,
) {
  final admin = SessionAuthenticator.confirmedAdmin(auth);
  app
    ..handleAs(
      getIntegrations,
      admin,
      (_, _, _) async => Ok(await integrations.list()),
    )
    ..handleAs(saveIntegrationKey, admin, (_, current, body) async {
      final accountId = current.details.accountId;
      final result = await integrations.save(body, accountId: accountId);
      return result.map((_) => const EmptyPayload());
    }, maxBodyBytes: 16 * 1024)
    ..handleAs(deleteIntegrationKey, admin, (_, current, body) async {
      final result = await integrations.delete(
        body.provider,
        accountId: current.details.accountId,
      );
      return result.map((_) => const EmptyPayload());
    });
}
