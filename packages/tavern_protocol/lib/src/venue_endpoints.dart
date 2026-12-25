import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

import 'opening_hours.dart';
import 'opening_hours_editing.dart';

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

/// `POST /api/v1/opening-hours/week`: changes the hours of a normal week. This
/// and the one below are for admins.
const saveWeeklyHours = Endpoint<SaveWeeklyHoursRequest, EmptyPayload>.post(
  '/api/v1/opening-hours/week',
  decodeRequest: SaveWeeklyHoursRequest.fromJson,
  encodeRequest: _encodeWeek,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/opening-hours/special-days`: changes the days with other hours.
///
/// A conflict names `date` if there is already such a day, and `periods` if the
/// hours of two special days overlap at night.
const changeSpecialDays = Endpoint<ChangeSpecialDaysRequest, EmptyPayload>.post(
  '/api/v1/opening-hours/special-days',
  decodeRequest: ChangeSpecialDaysRequest.fromJson,
  encodeRequest: _encodeSpecialDays,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeWeek(SaveWeeklyHoursRequest value) =>
    value.toJson();

Map<String, Object?> _encodeSpecialDays(ChangeSpecialDaysRequest value) =>
    value.toJson();

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeBootstrap(VenueBootstrap value) => value.toJson();

Map<String, Object?> _encodeHours(OpeningHoursDto value) => value.toJson();
