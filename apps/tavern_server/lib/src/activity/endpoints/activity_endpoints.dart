import 'package:realm_auth/realm_auth.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/activity_repository.dart';

/// Registers the route for the activity log, which only admins see.
void registerActivityEndpoints(
  RelicApp app,
  ActivityRepository activity,
  AuthService auth,
) => app.handleAs(
  getActivityLog,
  SessionAuthenticator.admin(auth),
  (_, _, body) => activity.read(body),
);
