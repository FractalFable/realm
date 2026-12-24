import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/stock_service.dart';

/// Registers the routes for the stock. All staff see and count it, and admins
/// decide what there is to count.
void registerStockEndpoints(
  RelicApp app,
  StockService stock,
  AuthService auth,
) {
  void change<Req>(
    Endpoint<Req, EmptyPayload> endpoint,
    SessionAuthenticator who,
    Future<ApiResult<void>> Function(Req body, String accountId) run,
  ) => app.handleAs(
    endpoint,
    who,
    (_, current, body) async => (await run(
      body,
      current.details.accountId,
    )).map((_) => const EmptyPayload()),
  );

  final anyone = SessionAuthenticator.anyone(auth);
  app.handleAs(getStock, anyone, (_, _, _) async => Ok(await stock.load()));
  change(countStock, anyone, (body, id) => stock.count(body, accountId: id));
  change(
    receiveStock,
    anyone,
    (body, id) => stock.receive(body, accountId: id),
  );
  change(
    openContainer,
    anyone,
    (body, id) => stock.openNext(body, accountId: id),
  );
  final admin = SessionAuthenticator.admin(auth);
  change(saveStockItem, admin, (body, _) => stock.save(body));
  change(deleteStockItem, admin, (body, _) => stock.delete(body.id));
}
