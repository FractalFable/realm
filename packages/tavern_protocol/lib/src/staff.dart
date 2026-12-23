import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'json_fields.dart';

/// Where a staff account stands.
enum StaffStatus {
  /// Has not picked a password yet.
  invited,

  /// Can sign in.
  active,

  /// Was switched off by an admin.
  disabled;

  /// Parses a [StaffStatus] from its [name].
  static StaffStatus fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'status', 'Unknown StaffStatus.'));
}

/// One person who works at the venue.
@immutable
class const StaffMemberDto({
  required final String accountId,

  /// `null` for an admin who came in with the setup link and has not said.
  required final String? displayName,
  required final String email,
  required final AccountRole role,
  required final StaffStatus status,
}) {
  /// Decodes a [StaffMemberDto] from JSON.
  factory StaffMemberDto.fromJson(Map<String, Object?> json) => StaffMemberDto(
    accountId: field(json, 'accountId'),
    displayName: field(json, 'displayName'),
    email: field(json, 'email'),
    role: AccountRole.fromName(field(json, 'role')),
    status: StaffStatus.fromName(field(json, 'status')),
  );

  /// Serializes this person to JSON.
  Map<String, Object?> toJson() => {
    'accountId': accountId,
    'displayName': displayName,
    'email': email,
    'role': role.name,
    'status': status.name,
  };

  /// What to call this person on screen.
  String get label => displayName ?? email;

  /// Copies this person with some values replaced.
  StaffMemberDto copyWith({
    String? displayName,
    AccountRole? role,
    StaffStatus? status,
  }) => StaffMemberDto(
    accountId: accountId,
    displayName: displayName ?? this.displayName,
    email: email,
    role: role ?? this.role,
    status: status ?? this.status,
  );

  @override
  bool operator ==(Object other) =>
      other is StaffMemberDto &&
      other.accountId == accountId &&
      other.displayName == displayName &&
      other.email == email &&
      other.role == role &&
      other.status == status;

  @override
  int get hashCode => Object.hash(accountId, displayName, email, role, status);

  @override
  String toString() => 'StaffMemberDto(${toJson()})';
}

/// Everyone who works at the venue, and the setting they share.
@immutable
class StaffListDto({
  required List<StaffMemberDto> members,

  /// Minutes without use after which someone is signed out.
  required final int idleMinutes,
}) {
  /// Decodes a [StaffListDto] from JSON.
  factory StaffListDto.fromJson(Map<String, Object?> json) => StaffListDto(
    members: listField(json, 'members', StaffMemberDto.fromJson),
    idleMinutes: field(json, 'idleMinutes'),
  );

  /// In the order to show them.
  final List<StaffMemberDto> members = List.unmodifiable(members);

  /// Serializes this list to JSON.
  Map<String, Object?> toJson() => {
    'members': [for (final member in members) member.toJson()],
    'idleMinutes': idleMinutes,
  };

  @override
  bool operator ==(Object other) =>
      other is StaffListDto &&
      listEquals(other.members, members) &&
      other.idleMinutes == idleMinutes;

  @override
  int get hashCode => Object.hash(Object.hashAll(members), idleMinutes);
}

/// Asks for an account for someone new.
@immutable
class const AddStaffRequest({
  required final String displayName,
  required final String email,
  required final AccountRole role,
}) {
  /// Decodes an [AddStaffRequest] from JSON.
  factory AddStaffRequest.fromJson(Map<String, Object?> json) =>
      AddStaffRequest(
        displayName: field(json, 'displayName'),
        email: field(json, 'email'),
        role: AccountRole.fromName(field(json, 'role')),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'displayName': displayName,
    'email': email,
    'role': role.name,
  };
}

/// Changes one thing about a person, so that it either happens or does not.
@immutable
class const UpdateStaffRequest._({
  required final String accountId,

  /// The new name, or `null` if this is about something else.
  final String? displayName,

  /// The new role, or `null` if this is about something else.
  final AccountRole? role,

  /// Whether to switch the account off or on, or `null` if this is about
  /// something else.
  final bool? isDisabled,
}) {
  /// Gives the person another name.
  const UpdateStaffRequest.rename(String accountId, String displayName)
    : this._(accountId: accountId, displayName: displayName);

  /// Gives the person another role, which signs them out.
  const UpdateStaffRequest.setRole(String accountId, AccountRole role)
    : this._(accountId: accountId, role: role);

  /// Switches the account off or on.
  const UpdateStaffRequest.setDisabled(
    String accountId, {
    required bool isDisabled,
  }) : this._(accountId: accountId, isDisabled: isDisabled);

  /// Decodes an [UpdateStaffRequest] from JSON.
  factory UpdateStaffRequest.fromJson(Map<String, Object?> json) {
    final request = UpdateStaffRequest._(
      accountId: field(json, 'accountId'),
      displayName: field(json, 'displayName'),
      role: switch (field<String?>(json, 'role')) {
        null => null,
        final name => AccountRole.fromName(name),
      },
      isDisabled: field(json, 'isDisabled'),
    );
    if (request.toJson().length != 2) {
      throw ArgumentError.value(json.keys, 'change', 'Expected one change.');
    }
    return request;
  }

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'accountId': accountId,
    'displayName': ?displayName,
    'role': ?role?.name,
    'isDisabled': ?isDisabled,
  };
}

/// Names one person.
@immutable
class const StaffIdRequest(final String accountId) {
  /// Decodes a [StaffIdRequest] from JSON.
  factory StaffIdRequest.fromJson(Map<String, Object?> json) =>
      StaffIdRequest(field(json, 'accountId'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'accountId': accountId};
}

/// Sets the idle limit for everyone.
@immutable
class const IdleLimitRequest(final int idleMinutes) {
  /// Decodes an [IdleLimitRequest] from JSON.
  factory IdleLimitRequest.fromJson(Map<String, Object?> json) =>
      IdleLimitRequest(field(json, 'idleMinutes'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'idleMinutes': idleMinutes};
}

/// The secret for someone's invite link. The server shows it only once.
///
/// It has no equality, and printing it does not show the token.
@immutable
class const StaffInviteDto({
  required final String accountId,
  required final String token,
  required final DateTime expiresAt,
}) {
  /// Decodes a [StaffInviteDto] from JSON.
  factory StaffInviteDto.fromJson(Map<String, Object?> json) => StaffInviteDto(
    accountId: field(json, 'accountId'),
    token: field(json, 'token'),
    expiresAt:
        DateTime.tryParse(field(json, 'expiresAt')) ??
        (throw ArgumentError.value(
          json['expiresAt'],
          'expiresAt',
          'Expected a time.',
        )),
  );

  /// Serializes this invite to JSON.
  Map<String, Object?> toJson() => {
    'accountId': accountId,
    'token': token,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
  };
}
