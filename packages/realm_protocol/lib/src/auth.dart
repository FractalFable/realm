import 'package:meta/meta.dart';

import 'endpoint.dart';

/// What an account may do.
enum AccountRole {
  /// Can also manage the other accounts, after confirming their password.
  admin,

  /// Everyone else.
  member;

  /// Parses an [AccountRole] from its [name].
  static AccountRole fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'role', 'Unknown AccountRole.'));
}

/// Who is signed in, and for how long.
@immutable
class const SessionDto({
  required final String accountId,
  required final String email,
  required final AccountRole role,

  /// Minutes without use after which the server ends the session.
  required final int idleMinutes,

  /// Whether an admin has confirmed their password for admin actions.
  final bool isElevated = false,
}) {
  /// Decodes a [SessionDto] from JSON.
  factory SessionDto.fromJson(Map<String, Object?> json) => SessionDto(
    accountId: _field(json, 'accountId'),
    email: _field(json, 'email'),
    role: AccountRole.fromName(_field(json, 'role')),
    idleMinutes: _field(json, 'idleMinutes'),
    isElevated: _field(json, 'isElevated'),
  );

  /// Serializes this session to JSON.
  Map<String, Object?> toJson() => {
    'accountId': accountId,
    'email': email,
    'role': role.name,
    'idleMinutes': idleMinutes,
    'isElevated': isElevated,
  };

  /// Copies this session with some values replaced.
  SessionDto copyWith({
    String? accountId,
    String? email,
    AccountRole? role,
    int? idleMinutes,
    bool? isElevated,
  }) => SessionDto(
    accountId: accountId ?? this.accountId,
    email: email ?? this.email,
    role: role ?? this.role,
    idleMinutes: idleMinutes ?? this.idleMinutes,
    isElevated: isElevated ?? this.isElevated,
  );

  @override
  bool operator ==(Object other) =>
      other is SessionDto &&
      other.accountId == accountId &&
      other.email == email &&
      other.role == role &&
      other.idleMinutes == idleMinutes &&
      other.isElevated == isElevated;

  @override
  int get hashCode =>
      Object.hash(accountId, email, role, idleMinutes, isElevated);

  @override
  String toString() => 'SessionDto(${toJson()})';
}

/// The session that a browser has, or none.
@immutable
class const ResumedSessionDto(
  /// Who is signed in, or `null`.
  final SessionDto? session,
) {
  /// Decodes a [ResumedSessionDto] from JSON.
  factory ResumedSessionDto.fromJson(Map<String, Object?> json) =>
      ResumedSessionDto(switch (_field<Map<String, Object?>?>(
        json,
        'session',
      )) {
        null => null,
        final session => SessionDto.fromJson(session),
      });

  /// Serializes this answer to JSON.
  Map<String, Object?> toJson() => {'session': session?.toJson()};

  @override
  bool operator ==(Object other) =>
      other is ResumedSessionDto && other.session == session;

  @override
  int get hashCode => session.hashCode;
}

/// Asks to sign in.
///
/// Like every request here that holds a password, it is only ever sent, so it
/// has no `copyWith` or equality, and printing it does not show the password.
@immutable
class const SignInRequest({
  required final String email,
  required final String password,
}) {
  /// Decodes a [SignInRequest] from JSON.
  factory SignInRequest.fromJson(Map<String, Object?> json) => SignInRequest(
    email: _field(json, 'email'),
    password: _secret(json, 'password'),
  );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'email': email, 'password': password};
}

/// Creates the first admin account.
@immutable
class const CompleteSetupRequest({
  /// From the one-time link that the server printed.
  required final String token,
  required final String email,
  required final String password,
}) {
  /// Decodes a [CompleteSetupRequest] from JSON.
  factory CompleteSetupRequest.fromJson(Map<String, Object?> json) =>
      CompleteSetupRequest(
        token: _secret(json, 'token'),
        email: _field(json, 'email'),
        password: _secret(json, 'password'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'token': token,
    'email': email,
    'password': password,
  };
}

/// Sets the first password of an account that an admin created.
@immutable
class const AcceptInviteRequest({
  /// From the one-time link that the admin passed on.
  required final String token,
  required final String password,
}) {
  /// Decodes an [AcceptInviteRequest] from JSON.
  factory AcceptInviteRequest.fromJson(Map<String, Object?> json) =>
      AcceptInviteRequest(
        token: _secret(json, 'token'),
        password: _secret(json, 'password'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'token': token, 'password': password};
}

/// Confirms the password of the account that is signed in.
@immutable
class const ConfirmPasswordRequest({required final String password}) {
  /// Decodes a [ConfirmPasswordRequest] from JSON.
  factory ConfirmPasswordRequest.fromJson(Map<String, Object?> json) =>
      ConfirmPasswordRequest(password: _secret(json, 'password'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'password': password};
}

/// Replaces the password of the account that is signed in.
@immutable
class const ChangePasswordRequest({
  required final String currentPassword,
  required final String newPassword,
}) {
  /// Decodes a [ChangePasswordRequest] from JSON.
  factory ChangePasswordRequest.fromJson(Map<String, Object?> json) =>
      ChangePasswordRequest(
        currentPassword: _secret(json, 'currentPassword'),
        newPassword: _secret(json, 'newPassword'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'currentPassword': currentPassword,
    'newPassword': newPassword,
  };
}

/// `POST /api/v1/auth/sign-in`: starts a session, in a cookie that scripts
/// cannot read.
const signIn = Endpoint<SignInRequest, SessionDto>.post(
  '/api/v1/auth/sign-in',
  decodeRequest: SignInRequest.fromJson,
  encodeRequest: _encodeSignIn,
  decodeResponse: SessionDto.fromJson,
  encodeResponse: _encodeSession,
  requiresAuth: false,
);

/// `POST /api/v1/auth/setup`: creates the first admin and signs them in.
const completeSetup = Endpoint<CompleteSetupRequest, SessionDto>.post(
  '/api/v1/auth/setup',
  decodeRequest: CompleteSetupRequest.fromJson,
  encodeRequest: _encodeSetup,
  decodeResponse: SessionDto.fromJson,
  encodeResponse: _encodeSession,
  requiresAuth: false,
);

/// `POST /api/v1/auth/invite`: sets the password and signs the person in.
const acceptInvite = Endpoint<AcceptInviteRequest, SessionDto>.post(
  '/api/v1/auth/invite',
  decodeRequest: AcceptInviteRequest.fromJson,
  encodeRequest: _encodeAccept,
  decodeResponse: SessionDto.fromJson,
  encodeResponse: _encodeSession,
  requiresAuth: false,
);

/// `POST /api/v1/auth/sign-out`: ends the session. Also fine without one, so
/// that signing out always works.
const signOut = Endpoint<EmptyPayload, EmptyPayload>.post(
  '/api/v1/auth/sign-out',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
  requiresAuth: false,
);

/// `POST /api/v1/auth/resume`: continues the session of this browser, if there
/// is one. For when an app starts, because nobody being signed in is no error
/// then.
const resumeSession = Endpoint<EmptyPayload, ResumedSessionDto>.post(
  '/api/v1/auth/resume',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: ResumedSessionDto.fromJson,
  encodeResponse: _encodeResumed,
  requiresAuth: false,
);

/// `GET /api/v1/auth/session`: who is signed in.
const getSession = Endpoint<EmptyPayload, SessionDto>.get(
  '/api/v1/auth/session',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: SessionDto.fromJson,
  encodeResponse: _encodeSession,
);

/// `POST /api/v1/auth/confirm-password`: lets an admin manage accounts.
const confirmPassword = Endpoint<ConfirmPasswordRequest, SessionDto>.post(
  '/api/v1/auth/confirm-password',
  decodeRequest: ConfirmPasswordRequest.fromJson,
  encodeRequest: _encodeConfirm,
  decodeResponse: SessionDto.fromJson,
  encodeResponse: _encodeSession,
);

/// `POST /api/v1/auth/change-password`: also ends every other session of the
/// account.
const changePassword = Endpoint<ChangePasswordRequest, SessionDto>.post(
  '/api/v1/auth/change-password',
  decodeRequest: ChangePasswordRequest.fromJson,
  encodeRequest: _encodeChange,
  decodeResponse: SessionDto.fromJson,
  encodeResponse: _encodeSession,
);

T _field<T>(Map<String, Object?> json, String key) => switch (json[key]) {
  final T value => value,
  final other => throw ArgumentError.value(other, key, 'Expected $T.'),
};

/// Like [_field], but the error does not repeat the value.
String _secret(Map<String, Object?> json, String key) => switch (json[key]) {
  final String value => value,
  _ => throw ArgumentError.value('(hidden)', key, 'Expected String.'),
};

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();

Map<String, Object?> _encodeResumed(ResumedSessionDto value) => value.toJson();

Map<String, Object?> _encodeSession(SessionDto value) => value.toJson();

Map<String, Object?> _encodeSignIn(SignInRequest value) => value.toJson();

Map<String, Object?> _encodeSetup(CompleteSetupRequest value) => value.toJson();

Map<String, Object?> _encodeAccept(AcceptInviteRequest value) => value.toJson();

Map<String, Object?> _encodeConfirm(ConfirmPasswordRequest value) =>
    value.toJson();

Map<String, Object?> _encodeChange(ChangePasswordRequest value) =>
    value.toJson();
