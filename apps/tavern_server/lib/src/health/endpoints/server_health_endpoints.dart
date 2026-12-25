import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/server_health_service.dart';

/// Registers the route for how the server is doing, which only admins see.
void registerServerHealthEndpoints(
  RelicApp app,
  ServerHealthService health,
  AuthService auth,
) => app.handleAs(
  getServerHealth,
  SessionAuthenticator.admin(auth),
  (_, _, _) async => Ok(await health.check()),
);
