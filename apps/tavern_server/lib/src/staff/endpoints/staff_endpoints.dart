import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../services/staff_service.dart';

/// Registers the routes for staff accounts. All but one's own profile are only
/// for admins who have confirmed their password.
void registerStaffEndpoints(RelicApp app, StaffService staff) {
  final confirmed = SessionAuthenticator.confirmedAdmin(staff.auth);
  app
    ..handleAs(
      getMyProfile,
      SessionAuthenticator.anyone(staff.auth),
      (_, current, _) => staff.find(current.details.accountId),
    )
    ..handleAs(getStaff, confirmed, (_, _, _) async => Ok(await staff.list()))
    ..handleAs(addStaff, confirmed, (_, admin, body) => staff.add(admin, body))
    ..handleAs(
      updateStaff,
      confirmed,
      (_, admin, body) => staff.update(admin, body),
    )
    ..handleAs(
      inviteStaffAgain,
      confirmed,
      (_, admin, body) => staff.inviteAgain(admin, body.accountId),
    )
    ..handleAs(
      setIdleLimit,
      confirmed,
      (_, admin, body) async => (await staff.setIdleLimit(
        admin,
        body.idleMinutes,
      )).map((_) => const EmptyPayload()),
    );
}
