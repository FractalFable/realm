import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;

import 'room_service.dart';

/// Registers `/api/v1/rooms` lobby endpoints.
void registerRoomEndpoints(RelicApp app, RoomService rooms, AuthService auth) {
  final anyone = SessionAuthenticator.anyone(auth);
  app
    ..handleAs(
      listRooms,
      anyone,
      (_, current, _) async =>
          Ok(await rooms.listRooms(current.details.accountId)),
    )
    ..handleAs(
      createRoom,
      anyone,
      (_, current, body) => rooms.createRoom(
        accountId: current.details.accountId,
        email: current.details.email,
        request: body,
      ),
    )
    ..handleAs(
      joinRoom,
      anyone,
      (_, current, body) => rooms.joinRoom(
        accountId: current.details.accountId,
        email: current.details.email,
        request: body,
      ),
    )
    ..handleAs(
      leaveRoom,
      anyone,
      (_, current, body) => rooms.leaveRoom(
        accountId: current.details.accountId,
        roomId: body.roomId,
      ),
    );
}
