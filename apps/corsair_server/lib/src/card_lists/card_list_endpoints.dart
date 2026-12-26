import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;

import 'card_list_service.dart';

/// Registers `/api/v1/card-lists`, where each player sees only their own.
void registerCardListEndpoints(
  RelicApp app,
  CardListService lists,
  AuthService auth,
) {
  final anyone = SessionAuthenticator.anyone(auth);
  app
    ..handleAs(
      getCardLists,
      anyone,
      (_, current, _) async => Ok(await lists.load(current.details.accountId)),
    )
    ..handleAs(
      changeCardLists,
      anyone,
      (_, current, body) => lists.change(current.details.accountId, body),
    );
}
