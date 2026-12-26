import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart' as endpoints;

/// Who is signed in, and their name if the app knows one.
typedef AuthProfile = ({String accountId, String? name});

/// Signs people in and out. The browser keeps the session in a cookie that this
/// app cannot read.
abstract interface class AuthRepository {
  /// Continues the session of this browser. The answer is `null` if nobody is
  /// signed in.
  Future<ApiResult<SessionDto?>> resume();

  /// Fetches who is signed in, which has to be someone. This counts as use of the session.
  Future<ApiResult<SessionDto>> currentSession();

  /// Fetches the profile of whoever is signed in.
  Future<ApiResult<AuthProfile>> myProfile();

  /// Signs someone in.
  Future<ApiResult<SessionDto>> signIn(SignInRequest request);

  /// Creates the first admin and signs them in.
  Future<ApiResult<SessionDto>> completeSetup(CompleteSetupRequest request);

  /// Sets an invited person's password and signs them in.
  Future<ApiResult<SessionDto>> acceptInvite(AcceptInviteRequest request);

  /// Lets an admin manage accounts for a while.
  Future<ApiResult<SessionDto>> confirmPassword(ConfirmPasswordRequest request);

  /// Replaces the password of whoever is signed in.
  Future<ApiResult<SessionDto>> changePassword(ChangePasswordRequest request);

  /// Ends the session on the server.
  Future<ApiResult<EmptyPayload>> signOut();
}

/// Talks to a server that has the accounts of `realm_auth`.
final class ApiAuthRepository implements AuthRepository {
  /// Creates a repository that calls the server through [_api].
  ///
  /// An app whose accounts have names gives [loadProfile].
  const ApiAuthRepository(this._api, {this.loadProfile});

  final ApiClient _api;

  /// Fetches the profile of whoever is signed in.
  final Future<ApiResult<AuthProfile>> Function()? loadProfile;

  @override
  Future<ApiResult<SessionDto?>> resume() async => (await _api.call(
    resumeSession,
    const EmptyPayload(),
  )).map((resumed) => resumed.session);

  @override
  Future<ApiResult<SessionDto>> currentSession() =>
      _api.call(getSession, const EmptyPayload());

  @override
  Future<ApiResult<AuthProfile>> myProfile() async => switch (loadProfile) {
    final loadProfile? => await loadProfile(),
    null => (await currentSession()).map(
      (session) => (accountId: session.accountId, name: null),
    ),
  };

  @override
  Future<ApiResult<SessionDto>> signIn(SignInRequest request) =>
      _api.call(endpoints.signIn, request);

  @override
  Future<ApiResult<SessionDto>> completeSetup(CompleteSetupRequest request) =>
      _api.call(endpoints.completeSetup, request);

  @override
  Future<ApiResult<SessionDto>> acceptInvite(AcceptInviteRequest request) =>
      _api.call(endpoints.acceptInvite, request);

  @override
  Future<ApiResult<SessionDto>> confirmPassword(
    ConfirmPasswordRequest request,
  ) => _api.call(endpoints.confirmPassword, request);

  @override
  Future<ApiResult<SessionDto>> changePassword(ChangePasswordRequest request) =>
      _api.call(endpoints.changePassword, request);

  @override
  Future<ApiResult<EmptyPayload>> signOut() =>
      _api.call(endpoints.signOut, const EmptyPayload());
}

/// Remembers one account in memory. For tests and previews.
final class FakeAuthRepository implements AuthRepository {
  /// Creates a fake where [session] is signed in already, if it is given.
  FakeAuthRepository({this.session, this.name});

  /// Who is signed in, or who will be after the next form.
  SessionDto? session;

  /// The person's name, or `null` if the admin has not entered one.
  String? name;

  /// The errors for the next calls of a method, by its name.
  final Map<String, List<ApiError>> errors = {};

  /// Every call so far: the name of the method and what it was sent.
  final List<(String, Map<String, Object?>)> calls = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  Future<ApiResult<T>> _answer<T>(
    String method,
    T Function() value, [
    Map<String, Object?> request = const {},
  ]) async {
    calls.add((method, request));
    final error = switch (errors[method]) {
      final list? when list.isNotEmpty => list.removeAt(0),
      _ => null,
    };
    if (delay case final delay?) {
      await delay;
    }
    return error == null ? Ok(value()) : Err(error);
  }

  SessionDto _signedIn() => session!;

  @override
  Future<ApiResult<SessionDto?>> resume() => _answer('resume', () => session);

  @override
  Future<ApiResult<SessionDto>> currentSession() async {
    if (session == null) {
      await delay;
      return Err(ApiError(code: .unauthorized, message: 'Please sign in.'));
    }
    return await _answer('currentSession', _signedIn);
  }

  @override
  Future<ApiResult<AuthProfile>> myProfile() =>
      _answer('myProfile', () => (accountId: session!.accountId, name: name));

  @override
  Future<ApiResult<SessionDto>> signIn(SignInRequest request) =>
      _answer('signIn', _signedIn, request.toJson());

  @override
  Future<ApiResult<SessionDto>> completeSetup(CompleteSetupRequest request) =>
      _answer('completeSetup', _signedIn, request.toJson());

  @override
  Future<ApiResult<SessionDto>> acceptInvite(AcceptInviteRequest request) =>
      _answer('acceptInvite', _signedIn, request.toJson());

  @override
  Future<ApiResult<SessionDto>> confirmPassword(
    ConfirmPasswordRequest request,
  ) => _answer(
    'confirmPassword',
    () => session = session!.copyWith(isElevated: true),
    request.toJson(),
  );

  @override
  Future<ApiResult<SessionDto>> changePassword(ChangePasswordRequest request) =>
      _answer('changePassword', _signedIn, request.toJson());

  @override
  Future<ApiResult<EmptyPayload>> signOut() => _answer('signOut', () {
    session = null;
    return const EmptyPayload();
  });
}
