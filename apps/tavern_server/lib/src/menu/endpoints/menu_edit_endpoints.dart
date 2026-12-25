import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../features/only_while.dart';
import '../services/menu_edit_service.dart';

/// Registers the routes that change the menu. All staff can mark an item as
/// sold out, and admins can do the rest. While the venue does
/// not have options ([hasOptions]), items have no choices and extras.
void registerMenuEditEndpoints(
  RelicApp app,
  MenuEditService menu,
  AuthService auth, {
  required bool Function() hasOptions,
}) {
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
  final anyone = SessionAuthenticator.anyone(auth);
  handle(setMenuItemAvailability, anyone, menu.setAvailability);
  handle(
    saveMenuItem,
    admin,
    // Nobody sees the options then, so nobody can mean to take them away.
    (body) => menu.saveItem(hasOptions() ? body : body.withoutOptionGroups()),
  );
  handle(moveMenuItem, admin, menu.moveItem);
  handle(deleteMenuItem, admin, (body) => menu.deleteItem(body.id));
  handle(saveMenuCategory, admin, menu.saveCategory);
  handle(moveMenuCategory, admin, menu.moveCategory);
  handle(deleteMenuCategory, admin, (body) => menu.deleteCategory(body.id));
  app
    ..handleAs(
      importMenu,
      admin,
      (_, _, body) => menu.import(body),
      maxBodyBytes: 1024 * 1024,
    )
    ..onlyWhile(hasOptions, '/api/v1/menu/options');
  handle(setMenuOptionAvailability, anyone, menu.setOptionAvailability);
  handle(saveOptionGroup, admin, menu.saveOptionGroup);
  handle(deleteOptionGroup, admin, (body) => menu.deleteOptionGroup(body.id));
}
