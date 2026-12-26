import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/happy_hour_service.dart';

/// Registers the routes with which admins plan happy hours, also while those
/// are turned off.
void registerHappyHourEndpoints(
  RelicApp app,
  HappyHourService happyHours,
  AuthService auth,
) {
  final admin = SessionAuthenticator.admin(auth);
  app
    ..handleAs(
      getHappyHours,
      admin,
      (_, _, _) async => Ok(await happyHours.load()),
    )
    ..handleAs(
      saveHappyHour,
      admin,
      (_, current, body) async => (await happyHours.save(
        body,
        by: current.details.accountId,
      )).map((_) => const EmptyPayload()),
    )
    ..handleAs(
      deleteHappyHour,
      admin,
      (_, current, body) async => (await happyHours.delete(
        body.id,
        by: current.details.accountId,
      )).map((_) => const EmptyPayload()),
    );
}
