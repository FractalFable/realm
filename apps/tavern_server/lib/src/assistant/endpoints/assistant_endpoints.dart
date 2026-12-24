import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/assistant_service.dart';

/// Registers the route for questions to the assistant, for all staff.
void registerAssistantEndpoints(
  RelicApp app,
  AssistantService assistant,
  AuthService auth,
) {
  // Every question costs the venue money. Staff share one address, so this
  // counts people.
  final questions = RateLimiter(maxRequests: 10);
  app.handleAs(
    askAssistant,
    SessionAuthenticator.anyone(auth),
    (_, current, body) async => questions.allowKey(current.details.accountId)
        ? await assistant.ask(body, isAdmin: current.details.role == .admin)
        : Err(ApiError(code: .rateLimited, message: 'Too many questions.')),
    maxBodyBytes: 512 * 1024,
  );
}
