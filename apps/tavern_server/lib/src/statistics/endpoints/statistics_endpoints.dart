import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/statistics_repository.dart';
import '../services/till_statistics_service.dart';

/// Registers the routes for the sales statistics, which only admins see.
void registerStatisticsEndpoints(
  RelicApp app,
  StatisticsRepository statistics,
  TillStatisticsService? till,
  AuthService auth,
) {
  final admin = SessionAuthenticator.admin(auth);
  app
    ..handleAs(
      getSalesStatistics,
      admin,
      (_, _, body) async => Ok(await statistics.sales(body)),
    )
    ..handleAs(
      getSalesExport,
      admin,
      (_, _, body) async => Ok(await statistics.export(body)),
    );
  if (till != null) {
    app.handleAs(
      getTillStatistics,
      admin,
      (_, _, body) async => Ok(await till.sales(body)),
    );
  }
}
