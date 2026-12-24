import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/stock_service.dart';

/// Registers the routes for the stock. All staff see it, and admins
/// decide what there is to count.
void registerStockEndpoints(
  RelicApp app,
  StockService stock,
  AuthService auth,
) {
  void change<Req>(
    Endpoint<Req, EmptyPayload> endpoint,
    SessionAuthenticator who,
    Future<ApiResult<void>> Function(Req body) run,
  ) => app.handleAs(
    endpoint,
    who,
    (_, _, body) async => (await run(body)).map((_) => const EmptyPayload()),
  );

  final anyone = SessionAuthenticator.anyone(auth);
  app.handleAs(getStock, anyone, (_, _, _) async => Ok(await stock.load()));
  final admin = SessionAuthenticator.admin(auth);
  change(saveStockItem, admin, stock.save);
  change(deleteStockItem, admin, (body) => stock.delete(body.id));
}
