import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../features/only_while.dart';
import '../services/menu_edit_service.dart';

/// Registers the routes that change the menu. All staff can mark an item as
/// sold out, and admins can do the rest. While the venue does
/// not have options ([hasOptions]), items have no choices and extras. While
/// it has no clock ([localTime] is `null`), categories cannot get hours.
void registerMenuEditEndpoints(
  RelicApp app,
  MenuEditService menu,
  AuthService auth, {
  required bool Function() hasOptions,
  required Future<DateTime?> Function() localTime,
}) {
  void handle<Req>(
    Endpoint<Req, EmptyPayload> endpoint,
    SessionAuthenticator who,
    Future<ApiResult<void>> Function(Req body, String by) run,
  ) => app.handleAs(
    endpoint,
    who,
    (_, current, body) async => (await run(
      body,
      current.details.accountId,
    )).map((_) => const EmptyPayload()),
  );

  final admin = SessionAuthenticator.admin(auth);
  final anyone = SessionAuthenticator.anyone(auth);
  handle(
    setMenuItemAvailability,
    anyone,
    (body, by) => menu.setAvailability(body, by: by),
  );
  handle(
    saveMenuItem,
    admin,
    // Nobody sees the options then, so nobody can mean to take them away.
    (body, by) =>
        menu.saveItem(hasOptions() ? body : body.withoutOptionGroups(), by: by),
  );
  handle(moveMenuItem, admin, (body, _) => menu.moveItem(body));
  handle(deleteMenuItem, admin, (body, by) => menu.deleteItem(body.id, by: by));
  handle(
    saveMenuCategory,
    admin,
    (body, by) async => await menu.saveCategory(
      body,
      by: by,
      hasClock: await localTime() != null,
    ),
  );
  handle(moveMenuCategory, admin, (body, _) => menu.moveCategory(body));
  handle(
    deleteMenuCategory,
    admin,
    (body, by) => menu.deleteCategory(body.id, by: by),
  );
  app
    ..handleAs(
      importMenu,
      admin,
      (_, current, body) => menu.import(body, by: current.details.accountId),
      maxBodyBytes: 1024 * 1024,
    )
    ..onlyWhile(hasOptions, '/api/v1/menu/options');
  handle(
    setMenuOptionAvailability,
    anyone,
    (body, by) => menu.setOptionAvailability(body, by: by),
  );
  handle(
    saveOptionGroup,
    admin,
    (body, by) => menu.saveOptionGroup(body, by: by),
  );
  handle(
    deleteOptionGroup,
    admin,
    (body, by) => menu.deleteOptionGroup(body.id, by: by),
  );
}
