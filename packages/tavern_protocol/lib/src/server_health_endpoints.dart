import 'package:realm_protocol/realm_protocol.dart';

import 'server_health.dart';

/// `GET /api/v1/server-health`: whether the server and what it depends on are
/// working. Only admins can call this.
const getServerHealth = Endpoint<EmptyPayload, ServerHealthDto>.get(
  '/api/v1/server-health',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: ServerHealthDto.fromJson,
  encodeResponse: _encodeHealth,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeHealth(ServerHealthDto value) => value.toJson();
