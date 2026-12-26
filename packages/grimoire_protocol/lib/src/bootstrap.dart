import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// The module that is on when the server keeps notes. Without it there are no
/// accounts, and the app shows a demo that keeps nothing.
const notesModule = 'notes';

/// `GET /api/v1/bootstrap`: the name of the app and what the server offers.
const getGrimoireBootstrap = Endpoint<EmptyPayload, AppBootstrap>.get(
  '/api/v1/bootstrap',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: AppBootstrap.fromJson,
  encodeResponse: _encodeBootstrap,
  requiresAuth: false,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();
Map<String, Object?> _encodeBootstrap(AppBootstrap value) => value.toJson();
