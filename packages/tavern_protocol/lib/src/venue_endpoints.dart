import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

import 'opening_hours.dart';

/// `GET /api/v1/bootstrap`: the venue's branding and what it offers.
const getVenueBootstrap = Endpoint<EmptyPayload, VenueBootstrap>.get(
  '/api/v1/bootstrap',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: VenueBootstrap.fromJson,
  encodeResponse: _encodeBootstrap,
  requiresAuth: false,
);

/// `GET /api/v1/opening-hours`: when the venue is open.
const getOpeningHours = Endpoint<EmptyPayload, OpeningHoursDto>.get(
  '/api/v1/opening-hours',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: OpeningHoursDto.fromJson,
  encodeResponse: _encodeHours,
  requiresAuth: false,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeBootstrap(VenueBootstrap value) => value.toJson();

Map<String, Object?> _encodeHours(OpeningHoursDto value) => value.toJson();
