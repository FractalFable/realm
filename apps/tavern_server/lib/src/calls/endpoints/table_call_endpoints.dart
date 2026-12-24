import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/table_call_service.dart';

/// Registers the routes for calls to the staff. Guests call from their table if
/// [canCall]. Everyone who works here sees the calls and finishes them.
void registerTableCallEndpoints(
  RelicApp app,
  TableCallService calls,
  AuthService auth, {
  required bool canCall,
  required RateLimiter reads,
  required bool trustProxy,
}) {
  if (canCall) {
    // Guests on the venue's Wi-Fi share one address, so a single table has a
    // limit of its own. It also holds back someone with a photo of the code.
    final perAddress = RateLimiter(maxRequests: 120, trustProxy: trustProxy);
    final perTable = RateLimiter(maxRequests: 10);
    app
      ..handle(
        callStaff,
        (_, body) async => perTable.allowKey(body.tableCode.value)
            ? (await calls.call(body)).map((_) => const EmptyPayload())
            : Err(_tooMany),
        limiter: perAddress,
        maxBodyBytes: 1024,
      )
      ..handle(
        getMyTableCalls,
        (_, body) => calls.mine(body),
        limiter: reads,
        maxBodyBytes: 1024,
      );
  }
  app
    ..handleAs(
      getOpenTableCalls,
      // The board asks again by itself after every change.
      SessionAuthenticator.inBackground(auth),
      (_, _, _) async => Ok(await calls.open()),
    )
    ..handleAs(
      finishTableCall,
      SessionAuthenticator.anyone(auth),
      (_, current, body) async => (await calls.finish(
        body,
        accountId: current.details.accountId,
      )).map((_) => const EmptyPayload()),
    );
}

final _tooMany = ApiError(
  code: .rateLimited,
  message: 'Too many calls from this table. Try again in a minute.',
);
