import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/shift_service.dart';

/// Registers the routes for the shift schedule. All staff can read it, and
/// admins change it.
void registerShiftEndpoints(
  RelicApp app,
  ShiftService shifts,
  AuthService auth,
) {
  final admin = SessionAuthenticator.admin(auth);
  void change<Req>(
    Endpoint<Req, EmptyPayload> endpoint,
    Future<ApiResult<void>> Function(Req body) run,
  ) => app.handleAs(
    endpoint,
    admin,
    (_, _, body) async => (await run(body)).map((_) => const EmptyPayload()),
  );

  app.handleAs(
    getSchedule,
    SessionAuthenticator.anyone(auth),
    (_, _, body) => shifts.load(body),
  );
  change(saveShift, shifts.save);
  change(deleteShift, (body) => shifts.delete(body.id));
  change(saveShiftType, shifts.saveType);
  change(deleteShiftType, (body) => shifts.deleteType(body.id));
}
