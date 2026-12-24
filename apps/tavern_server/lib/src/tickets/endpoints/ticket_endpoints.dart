import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/ticket_service.dart';

/// Registers the routes for the bar and kitchen displays, for everyone who
/// works here.
void registerTicketEndpoints(
  RelicApp app,
  TicketService tickets,
  AuthService auth,
) => app
  ..handleAs(
    getOpenTickets,
    // A display asks again by itself after every change.
    SessionAuthenticator.inBackground(auth),
    (_, _, _) async => Ok(await tickets.open()),
  )
  ..handleAs(
    finishTicket,
    SessionAuthenticator.anyone(auth),
    (_, current, body) async => (await tickets.finish(
      body,
      accountId: current.details.accountId,
    )).map((_) => const EmptyPayload()),
  );
