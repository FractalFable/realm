import 'package:realm_protocol/realm_protocol.dart';

import 'features.dart';

/// `GET /api/v1/features`: what the venue has turned on. This and the one below
/// are for admins. Everybody learns from `getVenueBootstrap` what is there for
/// them.
const getFeatures = Endpoint<EmptyPayload, FeaturesDto>.get(
  '/api/v1/features',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: FeaturesDto.fromJson,
  encodeResponse: _encodeFeatures,
);

/// `POST /api/v1/features/change`: turns a feature on or off, at once and for
/// everybody.
///
/// It refuses to turn something on that lacks a time zone or a place, or with a
/// time zone that does not exist, and names the field.
const changeFeature = Endpoint<ChangeFeatureRequest, FeaturesDto>.post(
  '/api/v1/features/change',
  decodeRequest: ChangeFeatureRequest.fromJson,
  encodeRequest: _encodeChange,
  decodeResponse: FeaturesDto.fromJson,
  encodeResponse: _encodeFeatures,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeChange(ChangeFeatureRequest value) =>
    value.toJson();

Map<String, Object?> _encodeFeatures(FeaturesDto value) => value.toJson();
