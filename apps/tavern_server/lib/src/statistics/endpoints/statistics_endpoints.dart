import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/statistics_repository.dart';

/// Registers the route for the sales statistics, which only admins see.
void registerStatisticsEndpoints(
  RelicApp app,
  StatisticsRepository statistics,
  AuthService auth,
) => app.handleAs(
  getSalesStatistics,
  SessionAuthenticator.admin(auth),
  (_, _, body) async => Ok(await statistics.sales(body)),
);
