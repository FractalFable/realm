import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/table_service.dart';

/// Registers the routes for tables. Guests can look up the one they scanned,
/// and admins manage them.
void registerTableEndpoints(
  RelicApp app,
  TableService tables,
  AuthService auth, {
  required RateLimiter limiter,
}) {
  final admin = SessionAuthenticator.admin(auth);
  void change<Req>(
    Endpoint<Req, EmptyPayload> endpoint,
    Future<ApiResult<void>> Function(Req body, String by) run,
  ) => app.handleAs(
    endpoint,
    admin,
    (_, current, body) async => (await run(
      body,
      current.details.accountId,
    )).map((_) => const EmptyPayload()),
  );

  app
    ..handle(
      findTable,
      (_, body) => tables.find(body),
      limiter: limiter,
      maxBodyBytes: 1024,
    )
    ..handleAs(getTables, admin, (_, _, _) async => Ok(await tables.list()));
  change(saveTable, (body, by) => tables.save(body, by: by));
  change(saveFloorPlan, (body, by) => tables.savePlan(body, by: by));
  change(renewTableCode, (body, by) => tables.renewCode(body.id, by: by));
  change(deleteTable, (body, by) => tables.delete(body.id, by: by));
}
