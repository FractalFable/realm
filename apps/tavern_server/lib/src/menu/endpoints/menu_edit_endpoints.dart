import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/menu_edit_service.dart';

/// Registers the routes that change the menu. All staff can mark an item as
/// sold out, and admins can do the rest.
void registerMenuEditEndpoints(
  RelicApp app,
  MenuEditService menu,
  AuthService auth,
) {
  void handle<Req>(
    Endpoint<Req, EmptyPayload> endpoint,
    SessionAuthenticator who,
    Future<ApiResult<void>> Function(Req body) run,
  ) => app.handleAs(
    endpoint,
    who,
    (_, _, body) async => (await run(body)).map((_) => const EmptyPayload()),
  );

  final admin = SessionAuthenticator.admin(auth);
  handle(
    setMenuItemAvailability,
    SessionAuthenticator.anyone(auth),
    menu.setAvailability,
  );
  handle(saveMenuItem, admin, menu.saveItem);
  handle(moveMenuItem, admin, menu.moveItem);
  handle(deleteMenuItem, admin, (body) => menu.deleteItem(body.id));
  handle(saveMenuCategory, admin, menu.saveCategory);
  handle(moveMenuCategory, admin, menu.moveCategory);
  handle(deleteMenuCategory, admin, (body) => menu.deleteCategory(body.id));
}
