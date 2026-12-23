import 'package:realm_protocol/realm_protocol.dart';

import 'staff.dart';

/// `GET /api/v1/staff/me`: the person who is signed in.
const getMyProfile = Endpoint<EmptyPayload, StaffMemberDto>.get(
  '/api/v1/staff/me',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: StaffMemberDto.fromJson,
  encodeResponse: _encodeMember,
);

/// `GET /api/v1/staff`: everyone. This and all below need an admin who has
/// confirmed their password.
const getStaff = Endpoint<EmptyPayload, StaffListDto>.get(
  '/api/v1/staff',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: StaffListDto.fromJson,
  encodeResponse: _encodeList,
);

/// `POST /api/v1/staff`: adds a person, who then needs the invite link.
const addStaff = Endpoint<AddStaffRequest, StaffInviteDto>.post(
  '/api/v1/staff',
  decodeRequest: AddStaffRequest.fromJson,
  encodeRequest: _encodeAdd,
  decodeResponse: StaffInviteDto.fromJson,
  encodeResponse: _encodeInvite,
);

/// `POST /api/v1/staff/update`: changes the name, the role, or whether the
/// person can sign in.
const updateStaff = Endpoint<UpdateStaffRequest, StaffMemberDto>.post(
  '/api/v1/staff/update',
  decodeRequest: UpdateStaffRequest.fromJson,
  encodeRequest: _encodeUpdate,
  decodeResponse: StaffMemberDto.fromJson,
  encodeResponse: _encodeMember,
);

/// `POST /api/v1/staff/invite`: a new link for someone who lost the password.
/// The old password and link stop working.
const inviteStaffAgain = Endpoint<StaffIdRequest, StaffInviteDto>.post(
  '/api/v1/staff/invite',
  decodeRequest: StaffIdRequest.fromJson,
  encodeRequest: _encodeId,
  decodeResponse: StaffInviteDto.fromJson,
  encodeResponse: _encodeInvite,
);

/// `POST /api/v1/staff/idle-limit`: when to sign out someone who forgot to.
const setIdleLimit = Endpoint<IdleLimitRequest, EmptyPayload>.post(
  '/api/v1/staff/idle-limit',
  decodeRequest: IdleLimitRequest.fromJson,
  encodeRequest: _encodeIdle,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeMember(StaffMemberDto value) => value.toJson();

Map<String, Object?> _encodeList(StaffListDto value) => value.toJson();

Map<String, Object?> _encodeAdd(AddStaffRequest value) => value.toJson();

Map<String, Object?> _encodeUpdate(UpdateStaffRequest value) => value.toJson();

Map<String, Object?> _encodeId(StaffIdRequest value) => value.toJson();

Map<String, Object?> _encodeIdle(IdleLimitRequest value) => value.toJson();

Map<String, Object?> _encodeInvite(StaffInviteDto value) => value.toJson();
