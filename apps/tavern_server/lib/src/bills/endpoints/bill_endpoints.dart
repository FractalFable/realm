import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/bill_service.dart';

/// Registers the routes for bills, for everyone who works here.
void registerBillEndpoints(RelicApp app, BillService bills, AuthService auth) {
  final anyone = SessionAuthenticator.anyone(auth);
  app
    ..handleAs(
      getOpenBills,
      // The screen asks again by itself after every change.
      SessionAuthenticator.inBackground(auth),
      (_, _, _) async => Ok(await bills.open()),
    )
    ..handleAs(
      recordPayment,
      anyone,
      (_, current, body) async => (await bills.pay(
        body,
        accountId: current.details.accountId,
      )).map((_) => const EmptyPayload()),
    )
    ..handleAs(
      getPaidBills,
      anyone,
      (_, _, body) async => Ok(await bills.paid(body)),
    )
    ..handleAs(
      undoPayment,
      anyone,
      (_, current, body) async => (await bills.undoPayment(
        body,
        accountId: current.details.accountId,
      )).map((_) => const EmptyPayload()),
    )
    ..handleAs(
      refundPayment,
      anyone,
      (_, current, body) async => (await bills.refund(
        body,
        accountId: current.details.accountId,
      )).map((_) => const EmptyPayload()),
    )
    ..handleAs(
      finishMoneyBack,
      anyone,
      (_, current, body) async => (await bills.finishMoneyBack(
        body.id,
        accountId: current.details.accountId,
      )).map((_) => const EmptyPayload()),
    )
    ..handleAs(
      discountBill,
      anyone,
      (_, current, body) async => (await bills.discount(
        body,
        accountId: current.details.accountId,
      )).map((_) => const EmptyPayload()),
    )
    ..handleAs(
      moveBill,
      anyone,
      (_, _, body) async =>
          (await bills.moveBill(body)).map((_) => const EmptyPayload()),
    )
    ..handleAs(
      moveOrder,
      anyone,
      (_, _, body) async =>
          (await bills.moveOrder(body)).map((_) => const EmptyPayload()),
    );
}
