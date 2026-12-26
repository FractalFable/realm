import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/feature_service.dart';

/// Registers the routes with which admins turn features on and off.
void registerFeatureEndpoints(
  RelicApp app,
  FeatureService features,
  AuthService auth,
) {
  final admin = SessionAuthenticator.admin(auth);
  app
    ..handleAs(getFeatures, admin, (_, _, _) async {
      await features.catchUp();
      return Ok(features.now);
    })
    ..handleAs(
      changeFeature,
      admin,
      (_, current, body) =>
          features.change(body, by: current.details.accountId),
    );
}
