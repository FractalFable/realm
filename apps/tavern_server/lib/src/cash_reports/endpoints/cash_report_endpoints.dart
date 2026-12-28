import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/cash_report_service.dart';

/// Registers the routes for cash reports, for everyone who works here. Only
/// admins can export them.
void registerCashReportEndpoints(
  RelicApp app,
  CashReportService reports,
  AuthService auth,
) {
  final anyone = SessionAuthenticator.anyone(auth);
  app
    ..handleAs(
      getOpenTakings,
      anyone,
      (_, current, _) async =>
          Ok(await reports.open(accountId: current.details.accountId)),
    )
    ..handleAs(
      saveCashReport,
      anyone,
      (_, current, body) =>
          reports.save(body, accountId: current.details.accountId),
    )
    ..handleAs(
      getCashReports,
      anyone,
      (_, current, body) async => Ok(
        await reports.list(
          body,
          accountId: current.details.accountId,
          isAdmin: current.details.role == .admin,
        ),
      ),
    )
    ..handleAs(
      getCashReportExport,
      SessionAuthenticator.admin(auth),
      (_, _, body) async => Ok(await reports.export(body)),
    );
}
