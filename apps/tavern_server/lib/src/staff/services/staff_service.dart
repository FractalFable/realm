import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/staff_repository.dart';

/// Manages the people who work at the venue: their account, which `realm_auth`
/// owns, and their name.
class StaffService(
  /// Signs them in and out.
  final AuthService auth,
  final AccountService _accounts,
  final StaffRepository _staff,
) {
  /// The person with this id.
  Future<ApiResult<StaffMemberDto>> find(String accountId) async =>
      switch (await _staff.find(accountId)) {
        null => Err(_notFound),
        final member => Ok(member),
      };

  /// Everyone, with the idle limit.
  Future<StaffListDto> list() async => StaffListDto(
    members: await _staff.list(),
    idleMinutes: await _accounts.idleMinutes(),
  );

  /// Adds a person and makes their invite.
  Future<ApiResult<StaffInviteDto>> add(
    CurrentSession admin,
    AddStaffRequest request,
  ) async {
    final name = normalizeDisplayName(request.displayName);
    if (name == null) {
      return Err(_invalidName);
    }
    final invite = await _accounts.create(
      admin,
      email: request.email,
      role: request.role,
      addProfile: (tx, id) => _staff.saveName(tx, id, name),
    );
    return invite.map(_toDto);
  }

  /// Makes a new invite, and ends the old password and sessions.
  Future<ApiResult<StaffInviteDto>> inviteAgain(
    CurrentSession admin,
    String accountId,
  ) async => (await _accounts.inviteAgain(admin, accountId)).map(_toDto);

  /// Makes the one change in [request].
  Future<ApiResult<StaffMemberDto>> update(
    CurrentSession admin,
    UpdateStaffRequest request,
  ) async {
    final id = request.accountId;
    final ApiResult<void> result;
    if (request.displayName case final input?) {
      final name = normalizeDisplayName(input);
      result = name == null
          ? Err(_invalidName)
          : await _accounts.updateProfile(
              admin,
              id,
              (tx) => _staff.rename(tx, id, name, by: admin.details.accountId),
            );
    } else if (request.role case final role?) {
      result = await _accounts.setRole(admin, id, role);
    } else if (request.isDisabled case final isDisabled?) {
      result = await _accounts.setDisabled(admin, id, isDisabled: isDisabled);
    } else {
      result = const Ok(null); // The contract does not let this through.
    }
    return switch (result) {
      Err(:final error) => Err(error),
      Ok() => await find(id),
    };
  }

  /// Sets after how many unused minutes people are signed out.
  Future<ApiResult<void>> setIdleLimit(CurrentSession admin, int minutes) =>
      _accounts.setIdleMinutes(admin, minutes);

  static StaffInviteDto _toDto(NewInvite invite) => StaffInviteDto(
    accountId: invite.accountId,
    token: invite.token,
    expiresAt: invite.expiresAt,
  );
}

final _notFound = ApiError(code: .notFound, message: 'No such account.');
final _invalidName = ApiError(
  code: .validationFailed,
  message: 'Enter a name of up to $maxDisplayNameLength characters.',
  fieldErrors: const {'displayName': 'invalid'},
);
