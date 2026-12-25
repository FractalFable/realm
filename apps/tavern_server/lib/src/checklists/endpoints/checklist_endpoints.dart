import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/checklist_service.dart';

/// Registers the routes for checklists. All staff see them and tick tasks off,
/// and admins change them.
void registerChecklistEndpoints(
  RelicApp app,
  ChecklistService checklists,
  AuthService auth,
) {
  final anyone = SessionAuthenticator.anyone(auth);
  final admin = SessionAuthenticator.admin(auth);
  app
    ..handleAs(
      getChecklists,
      // The staff app asks again by itself after every change.
      SessionAuthenticator.inBackground(auth),
      (_, _, _) async => Ok(await checklists.load()),
    )
    ..handleAs(
      getChecklistDay,
      anyone,
      (_, _, body) async => Ok(await checklists.loadDay(body)),
    )
    ..handleAs(
      tickTask,
      anyone,
      (_, current, body) async => (await checklists.tick(
        body,
        accountId: current.details.accountId,
      )).map((_) => const EmptyPayload()),
    )
    ..handleAs(
      saveChecklist,
      admin,
      (_, _, body) async =>
          (await checklists.save(body)).map((_) => const EmptyPayload()),
      // The longest one has 12,000 characters of up to 4 bytes each.
      maxBodyBytes: 128 * 1024,
    )
    ..handleAs(
      deleteChecklist,
      admin,
      (_, _, body) async =>
          (await checklists.delete(body.id)).map((_) => const EmptyPayload()),
    );
}
