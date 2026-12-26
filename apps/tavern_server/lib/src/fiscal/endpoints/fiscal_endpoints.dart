import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/fiscal_service.dart';

/// Registers the routes for fiscal receipts: for everyone who works here, and
/// the setup for admins who have confirmed their password.
void registerFiscalEndpoints(
  RelicApp app,
  FiscalService fiscal,
  AuthService auth,
) {
  final anyone = SessionAuthenticator.anyone(auth);
  final admin = SessionAuthenticator.confirmedAdmin(auth);
  app
    ..handleAs(
      getFiscalReceipts,
      // The screen asks again by itself after every change.
      SessionAuthenticator.inBackground(auth),
      (_, _, _) async => Ok(await fiscal.receipts()),
    )
    ..handleAs(
      retryFiscalReceipt,
      anyone,
      (_, current, body) async => (await fiscal.retry(
        body,
        accountId: current.details.accountId,
      )).map((_) => const EmptyPayload()),
    )
    ..handleAs(
      finishFiscalReceiptByHand,
      anyone,
      (_, current, body) async => (await fiscal.finishByHand(
        body,
        accountId: current.details.accountId,
      )).map((_) => const EmptyPayload()),
    )
    ..handleAs(
      finishFiscalCorrection,
      anyone,
      (_, current, body) async => (await fiscal.finishCorrection(
        body,
        accountId: current.details.accountId,
      )).map((_) => const EmptyPayload()),
    )
    ..handleAs(
      getFiscalSetup,
      admin,
      (_, _, _) async => Ok(await fiscal.setup()),
    )
    ..handleAs(
      saveFiscalSettings,
      admin,
      (_, current, body) async => (await fiscal.save(
        body,
        by: current.details.accountId,
      )).map((_) => const EmptyPayload()),
      // An article for each item of a long menu.
      maxBodyBytes: 512 * 1024,
    );
}
