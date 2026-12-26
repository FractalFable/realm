/// Grimoire's server. It keeps notes that only their owner can open.
library;

import 'package:grimoire_core/grimoire_core.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' hide Result;

import 'src/config/grimoire_server_config.dart';
import 'src/db/grimoire_database.dart';
import 'src/vaults/vault_endpoints.dart';

export 'src/config/grimoire_server_config.dart';
export 'src/db/grimoire_database.dart';
export 'src/vaults/vault_repository.dart';

/// The module that is on in the bootstrap when this server keeps notes.
const notesModule = 'notes';

/// Creates the Grimoire [RelicApp]. Without a [database] there are no accounts,
/// and the app shows a demo that keeps nothing.
RelicApp createGrimoireServerApp(
  GrimoireServerConfig config, {
  GrimoireDatabase? database,
}) {
  final bootstrap = AppBootstrap(
    branding: config.branding,
    capabilities: AppCapabilities(
      enabledModules: {'grimoire', if (database != null) notesModule},
    ),
  );
  RateLimiter reads() =>
      RateLimiter(maxRequests: 600, trustProxy: config.trustProxy);

  return createRealmApp(
    RealmServerSpec(
      serviceName: 'grimoire_server',
      bootstrapPayload: bootstrap.toJson,
      bootstrapLimiter: reads(),
    ),
    configureRoutes: (app) {
      app.get(
        '/api/v1/grimoire/status',
        (_) => jsonOk({
          'app': 'grimoire',
          'zeroKnowledgeSync': database != null,
          'supportedCiphers': [
            for (final suite in CipherSuite.values) suite.name,
          ],
        }),
      );
      if (database == null) {
        app.handleSignIn(
          resumeSession,
          (_, _) => const Ok(Reply(ResumedSessionDto(null))),
        );
        return;
      }
      registerAuthEndpoints(app, database.auth, trustProxy: config.trustProxy);
      registerVaultEndpoints(app, database.vaults, database.auth);
    },
  );
}
