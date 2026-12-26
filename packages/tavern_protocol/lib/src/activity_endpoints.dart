import 'package:realm_protocol/realm_protocol.dart';

import 'activity.dart';

/// `POST /api/v1/activity`: who gave discounts, removed something, gave money
/// back, and so on, some at a time. Only admins can call this. What to show is in
/// the body, because `GET` endpoints have no parameters.
///
/// An `after` that did not come from the server is refused as
/// [ApiErrorCode.validationFailed].
const getActivityLog = Endpoint<ActivityLogRequest, ActivityLogDto>.post(
  '/api/v1/activity',
  decodeRequest: ActivityLogRequest.fromJson,
  encodeRequest: _encodeRequest,
  decodeResponse: ActivityLogDto.fromJson,
  encodeResponse: _encodeLog,
);

Map<String, Object?> _encodeRequest(ActivityLogRequest value) => value.toJson();

Map<String, Object?> _encodeLog(ActivityLogDto value) => value.toJson();
