import 'dart:async';

import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:test/test.dart';

import 'test_database.dart';

const _password = 'kava ob petih';

void main() {
  final database = useDatabase();
  late DateTime now;
  late FastHasher hasher;
  late AuthService auth;
  setUp(() {
    now = DateTime.utc(2030);
    hasher = FastHasher();
    auth = AuthService(
      AuthRepository(database()),
      OneTimeTokenRepository(database()),
      hasher: hasher,
      hashes: HashQueue(concurrency: 1),
      clock: () => now,
    );
  });

  void wait(Duration time) => now = now.add(time);
  Future<ApiResult<NewSession>> signIn({
    String email = 'ana@example.com',
    String password = _password,
    String client = '192.0.2.1',
    String? device,
  }) => auth.signIn(
    email: email,
    password: password,
    client: client,
    deviceToken: device,
  );
  ApiErrorCode? code(ApiResult<Object?> result) => result.errorOrNull?.code;
  Future<CurrentSession> current(NewSession started) async =>
      (await auth.resume(started.token))!;

  test('signs in, resumes and signs out', () async {
    final ana = await addAccount(database());
    final started = (await signIn(email: ' Ana@Example.com ')).valueOrNull!;
    expect(
      started.session,
      SessionDto(
        accountId: ana.id,
        email: 'ana@example.com',
        role: .member,
        idleMinutes: 30,
      ),
    );
    expect((await auth.resume(started.token))!.details, started.session);
    expect(await auth.resume(started.deviceToken), isNull);
    await auth.signOut(started.token);
    expect(await auth.resume(started.token), isNull);
  });

  test('every refusal looks the same and costs one check', () async {
    await addAccount(database());
    await addAccount(database(), email: 'new@example.com', password: null);
    await addAccount(database(), email: 'gone@example.com');
    await database().execute(
      "UPDATE accounts SET disabled_at = now() WHERE email = 'gone@example.com'",
    );
    final errors = <ApiError>{};
    for (final (i, email) in [
      ...['ana@example.com', 'new@example.com', 'gone@example.com'],
      'nobody@example.com',
    ].indexed) {
      final password = i == 0 ? 'wrong password' : _password;
      errors.add((await signIn(email: email, password: password)).errorOrNull!);
      expect(hasher.checks, i + 1);
    }
    expect(errors.map((e) => (e.code, e.message)).toSet(), hasLength(1));
    // These can never be right, so they cost nothing.
    expect(code(await signIn(email: 'ana')), ApiErrorCode.unauthorized);
    expect(code(await signIn(password: 'x' * 129)), ApiErrorCode.unauthorized);
    expect(hasher.checks, 4);
  });

  test('repeated failures lock, the same for unknown addresses', () async {
    await addAccount(database());
    for (final email in ['ana@example.com', 'nobody@example.com']) {
      for (var i = 0; i < 5; i++) {
        final result = await signIn(email: email, password: 'wrong');
        expect(code(result), ApiErrorCode.unauthorized);
      }
      hasher.checks = 0;
      expect(code(await signIn(email: email)), ApiErrorCode.rateLimited);
      expect(hasher.checks, 0);
    }
    wait(const Duration(seconds: 30));
    expect((await signIn()).isOk, isTrue);
  });

  test('a stranger cannot lock out a browser that is known', () async {
    await addAccount(database());
    await addAccount(database(), email: 'bor@example.com');
    final device = (await signIn()).valueOrNull!.deviceToken;
    // Bor uses the same tablet, and it stays known to Ana.
    final bor = await signIn(email: 'bor@example.com', device: device);
    expect(bor.valueOrNull!.deviceToken, device);

    for (var i = 0; i < 40; i++) {
      await signIn(password: 'wrong');
    }
    expect(code(await signIn()), ApiErrorCode.rateLimited);
    expect((await signIn(device: device)).isOk, isTrue);

    // The tablet has its own limit, for each account.
    for (var i = 0; i < 5; i++) {
      await signIn(password: 'wrong', device: device);
    }
    expect(code(await signIn(device: device)), ApiErrorCode.rateLimited);
    expect(
      (await signIn(email: 'bor@example.com', device: device)).isOk,
      isTrue,
    );
  });

  test('a known browser gets 10 attempts a minute for each account', () async {
    await addAccount(database());
    await addAccount(database(), email: 'bor@example.com');
    final device = (await signIn()).valueOrNull!.deviceToken;
    await signIn(email: 'bor@example.com', device: device);
    for (var i = 0; i < 10; i++) {
      expect((await signIn(device: device)).isOk, isTrue);
    }
    expect(code(await signIn(device: device)), ApiErrorCode.rateLimited);
    final bor = await signIn(email: 'bor@example.com', device: device);
    expect(bor.isOk, isTrue);
    wait(const Duration(minutes: 1));
    expect((await signIn(device: device)).isOk, isTrue);
  });

  test('a device token that nobody gave out is replaced', () async {
    await addAccount(database());
    final started = (await signIn(device: 'planted')).valueOrNull!;
    expect(started.deviceToken, matches(r'^[A-Za-z0-9_-]{43}$'));
  });

  test('one address gets 30 attempts a minute', () async {
    for (var i = 0; i < 30; i++) {
      final result = await signIn(email: 'a$i@example.com');
      expect(code(result), ApiErrorCode.unauthorized);
    }
    expect(
      code(await signIn(email: 'b@example.com')),
      ApiErrorCode.rateLimited,
    );
    final other = await signIn(email: 'b@example.com', client: '192.0.2.2');
    expect(code(other), ApiErrorCode.unauthorized);
  });

  test('when the server is busy, attempts do not count', () async {
    await addAccount(database());
    final gate = Completer<void>();
    hasher.meanwhile = () => gate.future;
    final waiting = [
      for (var i = 0; i < 4; i++) signIn(email: 'other$i@example.com'),
    ];
    // Let them take the 4 places of this address.
    while (hasher.checks == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      expect(code(await signIn()), ApiErrorCode.serviceUnavailable);
    }
    gate.complete();
    await waiting.wait;
    expect((await signIn()).isOk, isTrue);
  });

  test('no session if the account is disabled during the check', () async {
    await addAccount(database());
    hasher.meanwhile = () =>
        database().execute('UPDATE accounts SET disabled_at = now()');
    expect(code(await signIn()), ApiErrorCode.unauthorized);
    final sessions = await database().execute('SELECT 1 FROM sessions');
    expect(sessions, isEmpty);
  });

  test('signing in renews a hash with an old cost', () async {
    final ana = await addAccount(database());
    await database().execute(
      Sql.named('UPDATE accounts SET password_hash = @hash'),
      parameters: {'hash': '\$argon2id\$older\$$_password'},
    );
    hasher.isBroken = true;
    final started = (await signIn()).valueOrNull!;
    expect(await auth.resume(started.token), isNotNull);
    hasher.isBroken = false;
    expect((await signIn()).isOk, isTrue);
    final after = await AuthRepository(database()).findById(ana.id);
    expect(after!.passwordHash, ana.passwordHash);
    expect((await signIn()).isOk, isTrue);
  });

  group('the setup link', () {
    Future<ApiResult<NewSession>> setUpAdmin(
      String? token, {
      String email = 'Boss@example.com',
      String password = _password,
    }) => auth.completeSetup(token: token!, email: email, password: password);

    test('creates the first admin, once', () async {
      final token = await auth.newSetupToken();
      final started = (await setUpAdmin(token)).valueOrNull!;
      expect(started.session.email, 'boss@example.com');
      expect(started.session.role, AccountRole.admin);
      expect(await auth.resume(started.token), isNotNull);
      expect((await signIn(email: 'boss@example.com')).isOk, isTrue);

      expect(code(await setUpAdmin(token)), ApiErrorCode.notFound);
      expect(await auth.newSetupToken(), isNull);
    });

    test('works for an hour, and a new one replaces it', () async {
      final first = await auth.newSetupToken();
      final second = await auth.newSetupToken();
      expect(code(await setUpAdmin(first)), ApiErrorCode.notFound);
      wait(const Duration(hours: 1));
      expect(code(await setUpAdmin(second)), ApiErrorCode.notFound);
      expect(code(await setUpAdmin('made up')), ApiErrorCode.notFound);
      expect(hasher.checks, 0);
    });

    test('says what is wrong, and still works after that', () async {
      final token = await auth.newSetupToken();
      final email = await setUpAdmin(token, email: 'boss');
      expect(email.errorOrNull!.fieldErrors, {'email': 'invalid'});
      final password = await setUpAdmin(token, password: 'password1234');
      expect(password.errorOrNull!.fieldErrors, {'password': 'tooCommon'});
      expect((await setUpAdmin(token)).isOk, isTrue);
    });

    test('two people at once make one admin', () async {
      final token = await auth.newSetupToken();
      final results = await [
        setUpAdmin(token),
        setUpAdmin(token, email: 'other@example.com'),
      ].wait;
      expect(results.where((result) => result.isOk), hasLength(1));
      final accounts = await database().execute('SELECT 1 FROM accounts');
      expect(accounts, hasLength(1));
    });

    test('stops working when there is an admin', () async {
      final token = await auth.newSetupToken();
      await addAccount(database(), role: 'admin');
      expect(code(await setUpAdmin(token)), ApiErrorCode.notFound);
    });

    test('is offered while no admin can sign in', () async {
      await addAccount(database());
      expect(await auth.newSetupToken(), isNotNull);
      await addAccount(
        database(),
        email: 'new@example.com',
        role: 'admin',
        password: null,
      );
      expect(await auth.newSetupToken(), isNotNull);
      await addAccount(database(), email: 'gone@example.com', role: 'admin');
      await database().execute(
        "UPDATE accounts SET disabled_at = now() WHERE email = 'gone@example.com'",
      );
      expect(await auth.newSetupToken(), isNotNull);
      await addAccount(database(), email: 'boss@example.com', role: 'admin');
      expect(await auth.newSetupToken(), isNull);
    });

    test('a reset locks out every admin, but no member', () async {
      final boss = await addAccount(
        database(),
        email: 'boss@example.com',
        role: 'admin',
      );
      await addAccount(database());
      final admin = (await signIn(email: 'boss@example.com')).valueOrNull!;
      final member = (await signIn()).valueOrNull!;

      final token = await auth.resetAdmins();
      expect(await auth.resume(admin.token), isNull);
      expect(await auth.resume(member.token), isNotNull);
      for (var i = 0; i < 6; i++) {
        final result = await signIn(
          email: 'boss@example.com',
          device: admin.deviceToken,
        );
        expect(result.isOk, isFalse);
      }

      // The same address keeps its account, and its lock is gone.
      final again = (await setUpAdmin(
        token,
        password: 'kava ob sedmih',
      )).valueOrNull!;
      expect(again.session.accountId, boss.id);
      final back = await signIn(
        email: 'boss@example.com',
        password: 'kava ob sedmih',
      );
      expect(back.isOk, isTrue);
    });

    test('after a reset, a shared tablet is not locked either', () async {
      await addAccount(database(), email: 'boss@example.com', role: 'admin');
      await addAccount(database());
      final tablet = (await signIn()).valueOrNull!.deviceToken;
      Future<ApiResult<NewSession>> boss(String password) =>
          signIn(email: 'boss@example.com', password: password, device: tablet);
      await boss(_password);
      for (var i = 0; i < 5; i++) {
        await boss('wrong');
      }
      expect(code(await boss(_password)), ApiErrorCode.rateLimited);

      final done = await auth.completeSetup(
        token: await auth.resetAdmins(),
        email: 'boss@example.com',
        password: 'kava ob sedmih',
        deviceToken: tablet,
      );
      expect(done.valueOrNull!.deviceToken, tablet);
      expect((await boss('kava ob sedmih')).isOk, isTrue);
    });

    test('takes over a member account without its old sessions', () async {
      final ana = await addAccount(database());
      final before = (await signIn()).valueOrNull!;
      final started = await setUpAdmin(
        await auth.newSetupToken(),
        email: ana.email,
      );
      expect(started.valueOrNull!.session.accountId, ana.id);
      expect(await auth.resume(before.token), isNull);
    });
  });

  group('for an admin who is signed in', () {
    late NewSession started;
    setUp(() async {
      await addAccount(database(), role: 'admin');
      started = (await signIn()).valueOrNull!;
    });

    test('confirming the password allows admin actions', () async {
      final session = await current(started);
      final wrong = await auth.confirmPassword(session, 'wrong');
      expect(code(wrong), ApiErrorCode.validationFailed);
      expect(wrong.errorOrNull!.fieldErrors, {'password': 'wrong'});
      expect((await current(started)).details.isElevated, isFalse);

      final right = await auth.confirmPassword(session, _password);
      expect(right.valueOrNull!.isElevated, isTrue);
      expect((await current(started)).details.isElevated, isTrue);
    });

    test('the fifth wrong password in a row ends the session', () async {
      final other = (await signIn()).valueOrNull!;
      final session = await current(started);
      for (var i = 0; i < 4; i++) {
        final result = await auth.confirmPassword(session, 'wrong');
        expect(code(result), ApiErrorCode.validationFailed);
      }
      expect(
        code(await auth.confirmPassword(session, 'wrong')),
        ApiErrorCode.unauthorized,
      );
      expect(await auth.resume(started.token), isNull);
      expect(await auth.resume(other.token), isNotNull);
      // It does not stop them from signing in again.
      expect((await signIn()).isOk, isTrue);
    });

    test('strangers cannot stop an admin from confirming', () async {
      for (var i = 0; i < 10; i++) {
        await signIn(password: 'wrong');
      }
      final result = await auth.confirmPassword(
        await current(started),
        _password,
      );
      expect(result.isOk, isTrue);
    });

    test('changing the password ends the other sessions', () async {
      final other = (await signIn()).valueOrNull!;
      Future<ApiResult<SessionDto>> change(String from, String to) async =>
          await auth.changePassword(
            await current(started),
            currentPassword: from,
            newPassword: to,
          );
      for (final (from, to, errors) in [
        (_password, 'short', {'newPassword': 'tooShort'}),
        (_password, 'password1234', {'newPassword': 'tooCommon'}),
        ('wrong', 'kava ob sedmih', {'currentPassword': 'wrong'}),
      ]) {
        final result = await change(from, to);
        expect(result.errorOrNull!.fieldErrors, errors);
      }
      expect(await auth.resume(other.token), isNotNull);

      expect((await change(_password, 'kava ob sedmih')).isOk, isTrue);
      expect(await auth.resume(started.token), isNotNull);
      expect(await auth.resume(other.token), isNull);
      expect(code(await signIn()), ApiErrorCode.unauthorized);
      expect((await signIn(password: 'kava ob sedmih')).isOk, isTrue);
    });
  });
}
