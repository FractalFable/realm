import 'package:realm_protocol/realm_protocol.dart';
import 'package:test/test.dart';

const _session = SessionDto(
  accountId: '7d0f3f0e-5a43-4c39-9d6e-0a4c2c1f7a55',
  email: 'ana@example.com',
  role: AccountRole.admin,
  idleMinutes: 30,
);

Matcher _refuses(String field) =>
    throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

void main() {
  test('a session survives the trip', () {
    for (final session in [
      _session,
      _session.copyWith(role: .member, isElevated: true, idleMinutes: 5),
    ]) {
      expect(SessionDto.fromJson(session.toJson()), session);
      expect(
        getSession.decodeResponse(getSession.encodeResponse(session)),
        session,
      );
    }
    expect(_session.copyWith(isElevated: true), isNot(_session));
    for (final resumed in [
      const ResumedSessionDto(null),
      const ResumedSessionDto(_session),
    ]) {
      final json = resumeSession.encodeResponse(resumed);
      expect(resumeSession.decodeResponse(json), resumed);
    }
  });

  test('a damaged session names the field', () {
    for (final (field, value) in [
      ('accountId', null),
      ('email', 7),
      ('role', 'owner'),
      ('idleMinutes', '30'),
      ('isElevated', null),
    ]) {
      expect(
        () => SessionDto.fromJson({..._session.toJson(), field: value}),
        _refuses(field),
      );
    }
  });

  test('requests with a password survive the trip', () {
    final request = signIn.decodeRequest(
      signIn.encodeRequest(
        const SignInRequest(email: 'ana@example.com', password: ' kava '),
      ),
    );
    expect((request.email, request.password), ('ana@example.com', ' kava '));
    final confirm = confirmPassword.decodeRequest(
      confirmPassword.encodeRequest(const .new(password: 'kava')),
    );
    expect(confirm.password, 'kava');
    final setup = completeSetup.decodeRequest(
      completeSetup.encodeRequest(
        const .new(token: 't', email: 'ana@example.com', password: 'kava'),
      ),
    );
    expect(
      (setup.token, setup.email, setup.password),
      ('t', 'ana@example.com', 'kava'),
    );
    final accept = acceptInvite.decodeRequest(
      acceptInvite.encodeRequest(const .new(token: 't', password: 'kava')),
    );
    expect((accept.token, accept.password), ('t', 'kava'));
    final change = changePassword.decodeRequest(
      changePassword.encodeRequest(
        const .new(currentPassword: 'kava', newPassword: 'čaj'),
      ),
    );
    expect((change.currentPassword, change.newPassword), ('kava', 'čaj'));
  });

  test('a password never shows up in text', () {
    const request = SignInRequest(email: 'ana@example.com', password: 'kava');
    expect('$request', isNot(contains('kava')));
    expect(
      () => SignInRequest.fromJson(const {
        'email': 'ana@example.com',
        'password': ['kava'],
      }),
      throwsA(
        isA<ArgumentError>()
            .having((e) => e.name, 'name', 'password')
            .having((e) => '$e', 'text', isNot(contains('kava'))),
      ),
    );
  });

  test(
    'only signing in and out, and one-time links, work without a session',
    () {
      expect(signIn.requiresAuth, isFalse);
      expect(signOut.requiresAuth, isFalse);
      expect(completeSetup.requiresAuth, isFalse);
      expect(acceptInvite.requiresAuth, isFalse);
      expect(resumeSession.requiresAuth, isFalse);
      expect(getSession.requiresAuth, isTrue);
      expect(confirmPassword.requiresAuth, isTrue);
      expect(changePassword.requiresAuth, isTrue);
    },
  );
}
