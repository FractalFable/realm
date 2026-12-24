import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/push_service.dart';

/// Registers the routes for notifications, for everyone who is signed in.
void registerPushEndpoints(RelicApp app, PushService push, AuthService auth) {
  // The app asks by itself after every sign-in.
  final signedIn = SessionAuthenticator.inBackground(auth);
  app
    ..handleAs(getPushKey, signedIn, (_, _, _) async => Ok(await push.key()))
    ..handleAs(
      subscribeToPush,
      signedIn,
      (_, current, body) async => (await push.subscribe(
        current,
        body,
      )).map((_) => const EmptyPayload()),
      maxBodyBytes: 4 * 1024,
    )
    ..handleAs(unsubscribeFromPush, signedIn, (_, current, body) async {
      await push.unsubscribe(current);
      return Ok(body);
    });
}
