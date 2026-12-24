import 'package:realm_protocol/realm_protocol.dart';

import 'integrations.dart';

/// `GET /api/v1/integrations`: which outside services have a key. This and all
/// below need an admin who has confirmed their password.
const getIntegrations = Endpoint<EmptyPayload, IntegrationListDto>.get(
  '/api/v1/integrations',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: IntegrationListDto.fromJson,
  encodeResponse: _encodeList,
);

/// `POST /api/v1/integrations/save`: saves a key. Nobody can read it again.
const saveIntegrationKey =
    Endpoint<SaveIntegrationKeyRequest, EmptyPayload>.post(
      '/api/v1/integrations/save',
      decodeRequest: SaveIntegrationKeyRequest.fromJson,
      encodeRequest: _encodeSave,
      decodeResponse: EmptyPayload.fromJson,
      encodeResponse: _encodeEmpty,
    );

/// `POST /api/v1/integrations/delete`: removes a saved key for good.
const deleteIntegrationKey = Endpoint<IntegrationRequest, EmptyPayload>.post(
  '/api/v1/integrations/delete',
  decodeRequest: IntegrationRequest.fromJson,
  encodeRequest: _encodeProvider,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeList(IntegrationListDto value) => value.toJson();

Map<String, Object?> _encodeSave(SaveIntegrationKeyRequest value) =>
    value.toJson();

Map<String, Object?> _encodeProvider(IntegrationRequest value) =>
    value.toJson();
