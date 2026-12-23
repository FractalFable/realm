import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart' as endpoints;

/// Manages the people who work at the venue. The server lets only admins do
/// this, and only after they have confirmed their password.
abstract interface class StaffRepository {
  /// Fetches everyone, and the idle limit.
  Future<ApiResult<StaffListDto>> fetch();

  /// Adds someone. The answer holds the secret for their invite link.
  Future<ApiResult<StaffInviteDto>> add(AddStaffRequest request);

  /// Changes one thing about someone.
  Future<ApiResult<StaffMemberDto>> update(UpdateStaffRequest request);

  /// Makes a new invite link. The old password and link stop working.
  Future<ApiResult<StaffInviteDto>> inviteAgain(String accountId);

  /// Sets after how many unused minutes people are signed out.
  Future<ApiResult<EmptyPayload>> setIdleLimit(int minutes);
}

/// Talks to the Tavern server.
final class ApiStaffRepository implements StaffRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiStaffRepository(this._api);

  final ApiClient _api;

  @override
  Future<ApiResult<StaffListDto>> fetch() =>
      _api.call(getStaff, const EmptyPayload());

  @override
  Future<ApiResult<StaffInviteDto>> add(AddStaffRequest request) =>
      _api.call(addStaff, request);

  @override
  Future<ApiResult<StaffMemberDto>> update(UpdateStaffRequest request) =>
      _api.call(updateStaff, request);

  @override
  Future<ApiResult<StaffInviteDto>> inviteAgain(String accountId) =>
      _api.call(inviteStaffAgain, StaffIdRequest(accountId));

  @override
  Future<ApiResult<EmptyPayload>> setIdleLimit(int minutes) =>
      _api.call(endpoints.setIdleLimit, IdleLimitRequest(minutes));
}

/// Keeps the staff in memory. For tests and previews.
///
/// It refuses what the server refuses, except for the last admin and wrong
/// input: put those in [errors].
final class FakeStaffRepository implements StaffRepository {
  /// Creates a fake with [members].
  FakeStaffRepository(this.members, {this.idleMinutes = 30});

  /// Everyone.
  List<StaffMemberDto> members;

  /// The idle limit.
  int idleMinutes;

  /// The errors for the next calls, whatever they are.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  /// How many invites it made. Their tokens are `token-1`, `token-2`, ...
  int invites = 0;

  /// Those who were invited, and then disabled before they came.
  final Set<String> _disabledEarly = {};

  Future<ApiResult<T>> _answer<T>(ApiResult<T> Function() run) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? run() : Err(error);
  }

  StaffInviteDto _invite(String accountId) => StaffInviteDto(
    accountId: accountId,
    token: 'token-${++invites}',
    expiresAt: DateTime.utc(2030, 1, 2, 3, 4),
  );

  ApiResult<StaffMemberDto> _change(
    String accountId,
    StaffMemberDto Function(StaffMemberDto member) change,
  ) {
    final index = members.indexWhere((member) => member.accountId == accountId);
    if (index < 0) {
      return Err(ApiError(code: .notFound, message: 'No such account.'));
    }
    members = [...members]..[index] = change(members[index]);
    return Ok(members[index]);
  }

  @override
  Future<ApiResult<StaffListDto>> fetch() => _answer(
    () => Ok(StaffListDto(members: members, idleMinutes: idleMinutes)),
  );

  @override
  Future<ApiResult<StaffInviteDto>> add(AddStaffRequest request) => _answer(() {
    final email = request.email.trim().toLowerCase();
    if (members.any((member) => member.email == email)) {
      return Err(
        ApiError(
          code: .conflict,
          message: 'Taken.',
          fieldErrors: const {'email': 'taken'},
        ),
      );
    }
    final id = 'new-${members.length}';
    members = [
      ...members,
      StaffMemberDto(
        accountId: id,
        displayName: request.displayName,
        email: email,
        role: request.role,
        status: .invited,
      ),
    ];
    return Ok(_invite(id));
  });

  @override
  Future<ApiResult<StaffMemberDto>> update(UpdateStaffRequest request) =>
      _answer(
        () => _change(request.accountId, (member) {
          final id = member.accountId;
          if (request.isDisabled == true && member.status == .invited) {
            _disabledEarly.add(id);
          }
          return member.copyWith(
            displayName: request.displayName,
            role: request.role,
            status: switch (request.isDisabled) {
              true => .disabled,
              false when member.status != .disabled => null,
              false => _disabledEarly.remove(id) ? .invited : .active,
              null => null,
            },
          );
        }),
      );

  @override
  Future<ApiResult<StaffInviteDto>> inviteAgain(String accountId) =>
      _answer(() {
        if (members.any(
          (member) =>
              member.accountId == accountId && member.status == .disabled,
        )) {
          return Err(ApiError(code: .conflict, message: 'Disabled.'));
        }
        return _change(
          accountId,
          (member) => member.copyWith(status: .invited),
        ).map((_) => _invite(accountId));
      });

  @override
  Future<ApiResult<EmptyPayload>> setIdleLimit(int minutes) => _answer(() {
    idleMinutes = minutes;
    return const Ok(EmptyPayload());
  });
}
