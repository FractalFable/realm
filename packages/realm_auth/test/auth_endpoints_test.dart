import 'dart:convert';
import 'dart:io';

import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' hide Result, SameSite;
import 'package:test/test.dart';

import 'test_database.dart';

const _manage = Endpoint<EmptyPayload, EmptyPayload>.post(
  '/api/v1/manage',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _empty,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _empty,
);

Map<String, Object?> _empty(EmptyPayload _) => const {};

void main() {
  final database = useDatabase();
  late HttpClient client;
  late int port;
  late AuthService auth;
  setUp(() async {
    auth = AuthService(
      AuthRepository(database()),
      OneTimeTokenRepository(database()),
      hasher: FastHasher(),
    );
    final app = RelicApp();
    registerAuthEndpoints(app, auth, trustProxy: false);
    app.handleAs(
      _manage,
      SessionAuthenticator.confirmedAdmin(auth),
      (_, _, body) => Ok(body),
    );
    final server = await app.serve(
      address: InternetAddress.loopbackIPv4,
      port: 0,
    );
    port = server.port;
    client = HttpClient();
    addTearDown(() async {
      client.close(force: true);
      await app.close();
    });
  });

  /// Calls [endpoint] with the cookies in [jar], and updates them.
  Future<(int, Map<String, Object?>)> call<Req>(
    Endpoint<Req, Object?> endpoint,
    Req body,
    Map<String, String> jar, {
    String site = 'same-origin',
  }) async {
    final request = await client.open(
      endpoint.method.wireName,
      '127.0.0.1',
      port,
      endpoint.path,
    );
    request.headers.set('sec-fetch-site', site);
    if (jar.isNotEmpty) {
      request.headers.set(
        'cookie',
        [for (final MapEntry(:key, :value) in jar.entries) '$key=$value']
            .join('; '),
      );
    }
    if (endpoint.method != .get) {
      request.write(jsonEncode(endpoint.encodeRequest(body)));
    }
    final response = await request.close();
    for (final cookie in response.cookies) {
      expect(cookie.name, startsWith('__Secure-'));
      expect((cookie.secure, cookie.httpOnly), (true, true));
      expect((cookie.path, cookie.domain), ('/api/', null));
      expect(cookie.sameSite, SameSite.strict);
      cookie.maxAge == 0
          ? jar.remove(cookie.name)
          : jar[cookie.name] = cookie.value;
    }
    final json = jsonDecode(await utf8.decodeStream(response));
    return (response.statusCode, json as Map<String, Object?>);
  }

  const none = EmptyPayload();
  const ana = SignInRequest(
    email: 'ana@example.com',
    password: 'kava ob petih',
  );

  test('a browser finds its session again, or that there is none', () async {
    await addAccount(database());
    final jar = <String, String>{};
    Future<Object?> resume(Map<String, String> jar) async {
      final (status, json) = await call(resumeSession, none, jar);
      expect(status, 200);
      return ResumedSessionDto.fromJson(json).session?.email;
    }

    expect(await resume(jar), isNull);
    await call(signIn, ana, jar);
    expect(await resume(jar), 'ana@example.com');
    final stolen = {...jar};
    await call(signOut, none, jar);
    expect(await resume(jar), isNull);
    expect(await resume(stolen), isNull);
  });

  test('the cookies carry a session from sign-in to sign-out', () async {
    await addAccount(database());
    final jar = <String, String>{};
    expect((await call(getSession, none, jar)).$1, 401);
    final (status, json) = await call(signIn, ana, jar);
    expect(status, 200);
    expect(SessionDto.fromJson(json).email, 'ana@example.com');
    expect(jar.keys, ['__Secure-realm_session', '__Secure-realm_device']);
    // The secrets are in the cookies only.
    for (final secret in jar.values) {
      expect(jsonEncode(json), isNot(contains(secret)));
    }
    expect((await call(getSession, none, jar)).$1, 200);

    final stolen = {...jar};
    expect((await call(signOut, none, jar)).$1, 200);
    expect(jar.keys, ['__Secure-realm_device']);
    expect((await call(getSession, none, stolen)).$1, 401);
    expect((await call(signOut, none, jar)).$1, 200);
  });

  test('a shift change ends the previous session', () async {
    await addAccount(database());
    await addAccount(database(), email: 'bor@example.com');
    final jar = <String, String>{};
    await call(signIn, ana, jar);
    final before = {...jar};
    await call(
      signIn,
      const SignInRequest(email: 'bor@example.com', password: 'no'),
      jar,
    );
    expect((await call(getSession, none, before)).$1, 200);
    final (_, json) = await call(
      signIn,
      const SignInRequest(email: 'bor@example.com', password: 'kava ob petih'),
      jar,
    );
    expect(json['email'], 'bor@example.com');
    expect(jar['__Secure-realm_device'], before['__Secure-realm_device']);
    expect((await call(getSession, none, before)).$1, 401);
  });

  test('another site cannot sign anyone in or out', () async {
    await addAccount(database());
    final jar = <String, String>{};
    for (final site in ['same-site', 'cross-site']) {
      expect((await call(signIn, ana, jar, site: site)).$1, 403);
      expect(jar, isEmpty);
    }
    await call(signIn, ana, jar);
    expect((await call(signOut, none, jar, site: 'same-site')).$1, 403);
    expect((await call(getSession, none, jar)).$1, 200);
  });

  test('managing accounts takes an admin who confirmed the password', () async {
    await addAccount(database());
    await addAccount(database(), email: 'boss@example.com', role: 'admin');
    const confirm = ConfirmPasswordRequest(password: 'kava ob petih');
    expect((await call(_manage, none, {})).$1, 401);

    final member = <String, String>{};
    await call(signIn, ana, member);
    expect((await call(confirmPassword, confirm, member)).$1, 403);
    expect((await call(_manage, none, member)).$1, 403);

    final admin = <String, String>{};
    await call(
      signIn,
      const SignInRequest(email: 'boss@example.com', password: 'kava ob petih'),
      admin,
    );
    expect((await call(_manage, none, admin)).$1, 403);
    expect((await call(confirmPassword, confirm, admin)).$1, 200);
    expect((await call(_manage, none, admin)).$1, 200);

    await database().execute("UPDATE accounts SET role = 'member'");
    expect((await call(_manage, none, admin)).$1, 403);
  });

  test('the setup link signs the first admin in', () async {
    final request = CompleteSetupRequest(
      token: (await auth.newSetupToken())!,
      email: ana.email,
      password: ana.password,
    );
    final jar = <String, String>{};
    expect(
      (await call(completeSetup, request, jar, site: 'cross-site')).$1,
      403,
    );
    expect((await call(completeSetup, request, jar)).$1, 200);
    final (_, session) = await call(getSession, none, jar);
    expect(session['role'], 'admin');
    expect((await call(completeSetup, request, {})).$1, 404);
  });

  test('an invite link signs the person in', () async {
    await addAccount(database(), email: 'boss@example.com', role: 'admin');
    final accounts = AccountService(database());
    final invite = (await accounts.create(
      await confirmedAdmin(auth, 'boss@example.com'),
      email: 'bor@example.com',
      role: .member,
    )).valueOrNull!;
    final request = AcceptInviteRequest(
      token: invite.token,
      password: 'kava ob petih',
    );
    // On a tablet where Ana is still signed in.
    await addAccount(database());
    final jar = <String, String>{};
    await call(signIn, ana, jar);
    final before = {...jar};
    expect((await call(acceptInvite, request, jar, site: 'none')).$1, 403);
    expect((await call(acceptInvite, request, jar)).$1, 200);
    final (_, session) = await call(getSession, none, jar);
    expect(session['email'], 'bor@example.com');
    expect((await call(getSession, none, before)).$1, 401);
    expect((await call(acceptInvite, request, {})).$1, 404);
  });

  test('a password can be changed', () async {
    await addAccount(database());
    final jar = <String, String>{};
    await call(signIn, ana, jar);
    final (status, _) = await call(
      changePassword,
      const ChangePasswordRequest(
        currentPassword: 'kava ob petih',
        newPassword: 'kava ob sedmih',
      ),
      jar,
    );
    expect(status, 200);
    expect((await call(signIn, ana, {})).$1, 401);
  });

  test('a guest at the same address cannot use up the limit', () async {
    await addAccount(database());
    final jar = <String, String>{};
    await call(signIn, ana, jar);
    const guess = SignInRequest(email: 'x@example.com', password: 'x');
    for (var i = 0; i < 700; i++) {
      await call(signIn, guess, {}, site: i.isEven ? 'same-origin' : 'none');
    }
    expect((await call(signIn, ana, {})).$1, 429);
    expect((await call(getSession, none, jar)).$1, 200);
    expect((await call(signIn, ana, jar)).$1, 200);
    expect((await call(signOut, none, jar)).$1, 200);
  });

  test('signing out works with a planted second cookie', () async {
    await addAccount(database());
    final jar = <String, String>{};
    await call(signIn, ana, jar);
    final request = await client.post('127.0.0.1', port, signOut.path);
    final token = jar['__Secure-realm_session'];
    request.headers
      ..set('sec-fetch-site', 'same-origin')
      ..set(
        'cookie',
        '__Secure-realm_session=planted; __Secure-realm_session=$token',
      );
    request.write('{}');
    final response = await request.close();
    await response.drain<void>();
    expect(response.statusCode, 200);
    expect((await call(getSession, none, jar)).$1, 401);
  });

  test('cookies that make no sense are the same as none', () async {
    await addAccount(database());
    final jar = <String, String>{};
    await call(signIn, ana, jar);
    final token = jar['__Secure-realm_session'];
    for (final header in [
      '',
      ';;=;',
      'a b="',
      '__Secure-realm_session',
      '__Secure-realm_session=',
      '__Secure-realm_session="x"',
      // A neighbouring site can plant a second one, but not remove ours.
      '__Secure-realm_session=$token; __Secure-realm_session=planted',
    ]) {
      final request = await client.get('127.0.0.1', port, getSession.path);
      request.headers.set('cookie', header);
      final response = await request.close();
      await response.drain<void>();
      expect(response.statusCode, 401, reason: header);
    }
  });
}
