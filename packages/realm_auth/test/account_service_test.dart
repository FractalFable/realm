import 'package:postgres/postgres.dart' show TxSession;
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_auth/src/repositories/one_time_token_repository.dart'
    show lockAccounts;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:test/test.dart';

import 'test_database.dart';

const _password = 'kava ob petih';

void main() {
  final database = useDatabase();
  late DateTime now;
  late FastHasher hasher;
  late AuthService auth;
  late AccountService accounts;
  late Account boss;
  late CurrentSession admin;
  setUp(() async {
    now = DateTime.utc(2030);
    hasher = FastHasher();
    auth = AuthService(
      AuthRepository(database()),
      OneTimeTokenRepository(database()),
      hasher: hasher,
      clock: () => now,
    );
    accounts = AccountService(database(), clock: () => now);
    boss = await addAccount(
      database(),
      email: 'boss@example.com',
      role: 'admin',
    );
    admin = await confirmedAdmin(auth, 'boss@example.com');
  });

  ApiErrorCode? code(ApiResult<Object?> result) => result.errorOrNull?.code;
  Future<ApiResult<NewSession>> signIn(
    String email, {
    String password = _password,
  }) => auth.signIn(email: email, password: password, client: '192.0.2.1');
  Future<ApiResult<NewSession>> accept(
    NewInvite invite, {
    String password = _password,
  }) => auth.acceptInvite(token: invite.token, password: password);
  Future<NewInvite> invite({String email = 'ana@example.com'}) async =>
      (await accounts.create(admin, email: email, role: .member)).valueOrNull!;

  test('an invited person sets a password and is signed in', () async {
    final ana = await invite(email: ' Ana@Example.com');
    expect(ana.expiresAt, now.add(const Duration(hours: 24)));
    expect(code(await signIn('ana@example.com')), ApiErrorCode.unauthorized);
    final weak = await accept(ana, password: 'password1234');
    expect(weak.errorOrNull!.fieldErrors, {'password': 'tooCommon'});

    final started = (await accept(ana)).valueOrNull!;
    expect(started.session.accountId, ana.accountId);
    expect(started.session.role, AccountRole.member);
    expect((await signIn('ana@example.com')).isOk, isTrue);
    expect(code(await accept(ana)), ApiErrorCode.notFound);
  });

  test('an invite ends after 24 hours', () async {
    final ana = await invite();
    now = now.add(const Duration(hours: 24));
    expect(code(await accept(ana)), ApiErrorCode.notFound);
  });

  test('two people with the same link make one password', () async {
    final ana = await invite();
    final results = await [
      accept(ana),
      accept(ana, password: 'kava ob sedmih'),
    ].wait;
    expect(results.where((result) => result.isOk), hasLength(1));
  });

  test('a setup link is not an invite, nor the other way round', () async {
    final ana = await invite();
    await database().execute('UPDATE accounts SET password_hash = NULL');
    final setup = (await auth.newSetupToken())!;
    final asInvite = await auth.acceptInvite(token: setup, password: _password);
    expect(code(asInvite), ApiErrorCode.notFound);
    final asSetup = await auth.completeSetup(
      token: ana.token,
      email: 'ana@example.com',
      password: _password,
    );
    expect(code(asSetup), ApiErrorCode.notFound);
  });

  test('refuses an address that is taken or not one', () async {
    await invite();
    final taken = await accounts.create(
      admin,
      email: 'ANA@example.com',
      role: .admin,
    );
    expect(code(taken), ApiErrorCode.conflict);
    expect(taken.errorOrNull!.fieldErrors, {'email': 'taken'});
    final invalid = await accounts.create(admin, email: 'ana', role: .member);
    expect(invalid.errorOrNull!.fieldErrors, {'email': 'invalid'});
  });

  test('no account without its profile', () async {
    await expectLater(
      accounts.create(
        admin,
        email: 'ana@example.com',
        role: .member,
        addProfile: (tx, id) => throw StateError('no profile'),
      ),
      throwsStateError,
    );
    final left = await AuthRepository(database())
        .findByEmail('ana@example.com');
    expect(left, isNull);
  });

  test('inviting again ends the old password, sessions and link', () async {
    final first = await invite();
    final second = (await accounts.inviteAgain(
      admin,
      first.accountId,
    )).valueOrNull!;
    expect(code(await accept(first)), ApiErrorCode.notFound);
    final started = (await accept(second)).valueOrNull!;

    // Someone guessed until the address was locked.
    for (var i = 0; i < 6; i++) {
      await signIn('ana@example.com', password: 'wrong');
    }
    final third = (await accounts.inviteAgain(
      admin,
      first.accountId,
    )).valueOrNull!;
    expect(await auth.resume(started.token), isNull);
    expect((await accept(third, password: 'kava ob sedmih')).isOk, isTrue);
    expect(code(await signIn('ana@example.com')), ApiErrorCode.unauthorized);
    final back = await signIn('ana@example.com', password: 'kava ob sedmih');
    expect(back.isOk, isTrue);
  });

  test('the host can invite members without an admin', () async {
    final ana = await accounts.createFromHost(' Ana@Example.com');
    final started = await accept(ana.valueOrNull!);
    expect(started.valueOrNull!.session.role, AccountRole.member);
    expect(
      code(await accounts.createFromHost('ana@example.com')),
      ApiErrorCode.conflict,
    );
    expect(
      code(await accounts.createFromHost('ana')),
      ApiErrorCode.validationFailed,
    );
    expect((await signIn('ana@example.com')).isOk, isTrue);

    final again = await accounts.inviteAgainFromHost('ANA@example.com');
    expect(again.valueOrNull!.accountId, ana.valueOrNull!.accountId);
    expect(await auth.resume(started.valueOrNull!.token), isNull);
    expect(code(await signIn('ana@example.com')), ApiErrorCode.unauthorized);
    expect((await accept(again.valueOrNull!)).isOk, isTrue);
  });

  test('the host invites neither admins, disabled people, nor nobody '
      'again', () async {
    final ana = await invite();
    await accept(ana);
    await accounts.setDisabled(admin, ana.accountId, isDisabled: true);
    for (final email in [
      'boss@example.com',
      'ana@example.com',
      'nobody@example.com',
    ]) {
      expect(
        code(await accounts.inviteAgainFromHost(email)),
        ApiErrorCode.notFound,
        reason: email,
      );
    }
    expect((await signIn('boss@example.com')).isOk, isTrue);
  });

  test('the host disables members, and lets them in again', () async {
    final ana = await invite();
    final started = (await accept(ana)).valueOrNull!;
    final session = (await auth.resume(started.token))!;
    expect(await auth.isStillOpen(session), isTrue);
    Future<ApiResult<void>> disable(String email, {bool isDisabled = true}) =>
        accounts.setDisabledFromHost(email, isDisabled: isDisabled);

    expect((await disable('ANA@example.com')).isOk, isTrue);
    expect((await disable('ana@example.com')).isOk, isTrue);
    expect(await auth.isStillOpen(session), isFalse);
    expect(await auth.resume(started.token), isNull);
    expect(code(await signIn('ana@example.com')), ApiErrorCode.unauthorized);

    expect((await disable('ana@example.com', isDisabled: false)).isOk, isTrue);
    expect(await auth.resume(started.token), isNull);
    expect((await signIn('ana@example.com')).isOk, isTrue);

    for (final email in ['boss@example.com', 'nobody@example.com']) {
      expect(code(await disable(email)), ApiErrorCode.notFound, reason: email);
    }
    expect((await signIn('boss@example.com')).isOk, isTrue);
  });

  test('a disabled account cannot be used until it is enabled', () async {
    final ana = await invite();
    final started = (await accept(ana)).valueOrNull!;
    Future<void> disable({required bool isDisabled}) async {
      final result = await accounts.setDisabled(
        admin,
        ana.accountId,
        isDisabled: isDisabled,
      );
      expect(result.isOk, isTrue);
    }

    await disable(isDisabled: true);
    expect(await auth.resume(started.token), isNull);
    expect(code(await signIn('ana@example.com')), ApiErrorCode.unauthorized);
    expect(
      code(await accounts.inviteAgain(admin, ana.accountId)),
      ApiErrorCode.conflict,
    );
    await disable(isDisabled: false);
    expect(await auth.resume(started.token), isNull);
    expect((await signIn('ana@example.com')).isOk, isTrue);
  });

  test('disabling also ends an invite that is on its way', () async {
    final ana = await invite();
    await accounts.setDisabled(admin, ana.accountId, isDisabled: true);
    expect(code(await accept(ana)), ApiErrorCode.notFound);
    await accounts.setDisabled(admin, ana.accountId, isDisabled: false);
    expect(code(await accept(ana)), ApiErrorCode.notFound);
  });

  test('disabled while the password is hashed: no way in', () async {
    final ana = await invite();
    hasher.meanwhile = () =>
        accounts.setDisabled(admin, ana.accountId, isDisabled: true);
    expect(code(await accept(ana)), ApiErrorCode.notFound);
  });

  test('accepting and changing an account at once do not block', () async {
    for (var i = 0; i < 20; i++) {
      final ana = await invite(email: 'ana$i@example.com');
      final results = await [
        accept(ana),
        accounts.setRole(admin, ana.accountId, .admin),
        accounts.setDisabled(admin, ana.accountId, isDisabled: true),
      ].wait;
      expect(results.skip(1).every((result) => result.isOk), isTrue);
      if (results.first.valueOrNull case final NewSession started) {
        expect(await auth.resume(started.token), isNull);
      }
    }
  });

  test('a new role ends the sessions, but keeps an invite', () async {
    final ana = await invite();
    await accounts.setRole(admin, ana.accountId, .admin);
    final started = (await accept(ana)).valueOrNull!;
    expect(started.session.role, AccountRole.admin);
    await accounts.setRole(admin, ana.accountId, .admin);
    expect(await auth.resume(started.token), isNotNull);
    await accounts.setRole(admin, ana.accountId, .member);
    expect(await auth.resume(started.token), isNull);
    final again = (await signIn('ana@example.com')).valueOrNull!;
    expect(again.session.role, AccountRole.member);
  });

  test('there is always an admin left who can sign in', () async {
    final started = (await signIn('boss@example.com')).valueOrNull!;
    // This one has no password yet, so it does not count.
    await accounts.create(admin, email: 'new@example.com', role: .admin);
    for (final change in [
      () => accounts.setRole(admin, boss.id, .member),
      () => accounts.setDisabled(admin, boss.id, isDisabled: true),
      () => accounts.inviteAgain(admin, boss.id),
    ]) {
      expect(code(await change()), ApiErrorCode.conflict);
    }
    expect(await auth.resume(started.token), isNotNull);

    final other = await addAccount(
      database(),
      email: 'other@example.com',
      role: 'admin',
    );
    final results = await [
      accounts.setRole(admin, boss.id, .member),
      accounts.setDisabled(admin, other.id, isDisabled: true),
    ].wait;
    expect(results.where((result) => result.isOk), hasLength(1));
  });

  test('an admin who was locked out meanwhile changes nothing', () async {
    final ana = await invite();
    await accept(ana);
    final changes = <String, Future<ApiResult<Object?>> Function()>{
      'create': () =>
          accounts.create(admin, email: 'x@example.com', role: .admin),
      'inviteAgain': () => accounts.inviteAgain(admin, ana.accountId),
      'setRole': () => accounts.setRole(admin, ana.accountId, .admin),
      'setDisabled': () =>
          accounts.setDisabled(admin, ana.accountId, isDisabled: true),
      'updateProfile': () => accounts.updateProfile(
        admin,
        ana.accountId,
        (_) => throw StateError('saved'),
      ),
      'setIdleMinutes': () => accounts.setIdleMinutes(admin, 5),
    };
    // The server was reset while the requests waited for their turn.
    late Future<List<ApiResult<Object?>>> waiting;
    await database().runTx((tx) async {
      await lockAccounts(tx);
      waiting = [for (final change in changes.values) change()].wait;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await tx.execute('DELETE FROM sessions');
      await tx.execute(
        "UPDATE accounts SET password_hash = NULL WHERE role = 'admin'",
      );
    });
    final results = await waiting;
    for (final (index, name) in changes.keys.indexed) {
      expect(code(results[index]), ApiErrorCode.unauthorized, reason: name);
    }
    final added = await AuthRepository(database()).findByEmail('x@example.com');
    expect(added, isNull);
    expect(
      (await signIn('ana@example.com')).valueOrNull!.session.role,
      AccountRole.member,
    );
  });

  test('only a confirmed admin changes accounts', () async {
    final started = (await signIn('boss@example.com')).valueOrNull!;
    final unconfirmed = (await auth.resume(started.token))!;
    expect(
      code(await accounts.setIdleMinutes(unconfirmed, 5)),
      ApiErrorCode.unauthorized,
    );
  });

  test('changes a profile only with its account', () async {
    final ana = await invite();
    final seen = <String>[];
    Future<void> save(TxSession tx) async => seen.add('saved');
    final done = await accounts.updateProfile(admin, ana.accountId, save);
    expect(done.isOk, isTrue);
    final missing = await accounts.updateProfile(admin, 'x', save);
    expect(code(missing), ApiErrorCode.notFound);
    expect(seen, ['saved']);
  });

  test('tells the app what changed, and only that', () async {
    final heard = <(AccountChange, String?)>[];
    var fails = false;
    accounts = AccountService(
      database(),
      clock: () => now,
      onChanged: (tx, change, {required by, required accountId}) async {
        expect(by, boss.id);
        if (fails) {
          throw StateError('The log is full.');
        }
        heard.add((change, accountId));
      },
    );
    final id = (await invite()).accountId;
    await accounts.setRole(admin, id, .member); // As it is.
    await accounts.setRole(admin, id, .admin);
    await accounts.setDisabled(admin, id, isDisabled: false); // As it is.
    await accounts.setDisabled(admin, id, isDisabled: true);
    await accounts.setDisabled(admin, id, isDisabled: true);
    await accounts.setDisabled(admin, id, isDisabled: false);
    await accounts.inviteAgain(admin, id);
    await accounts.setIdleMinutes(admin, 30); // As it is.
    await accounts.setIdleMinutes(admin, 60);
    // Refused, so nothing has changed. The first is no address.
    await accounts.create(admin, email: 'ana', role: .member);
    await accounts.create(admin, email: 'ana@example.com', role: .member);
    expect(heard, [
      (AccountChange.created, id),
      (AccountChange.roleChanged, id),
      (AccountChange.disabled, id),
      (AccountChange.enabled, id),
      (AccountChange.invitedAgain, id),
      (AccountChange.idleMinutesChanged, null),
    ]);
    // There is no change that the app does not know of.
    fails = true;
    await expectLater(accounts.setIdleMinutes(admin, 90), throwsStateError);
    expect(await accounts.idleMinutes(), 60);
  });

  test('an account that does not exist is an answer, not an error', () async {
    for (final id in ['', 'x', '7d0f3f0e-5a43-4c39-9d6e-0a4c2c1f7a55']) {
      for (final result in [
        await accounts.setRole(admin, id, .admin),
        await accounts.setDisabled(admin, id, isDisabled: true),
        await accounts.inviteAgain(admin, id),
      ]) {
        expect(code(result), ApiErrorCode.notFound);
      }
    }
  });

  test('the idle limit applies to sessions that are open', () async {
    final started = (await signIn('boss@example.com')).valueOrNull!;
    for (final minutes in [4, 121]) {
      expect(
        code(await accounts.setIdleMinutes(admin, minutes)),
        ApiErrorCode.validationFailed,
      );
    }
    expect(await accounts.idleMinutes(), 30);
    await accounts.setIdleMinutes(admin, 120);
    await accounts.setIdleMinutes(admin, 5);
    expect(await accounts.idleMinutes(), 5);
    now = now.add(const Duration(minutes: 4));
    expect((await auth.resume(started.token))!.details.idleMinutes, 5);
    now = now.add(const Duration(minutes: 5));
    expect(await auth.resume(started.token), isNull);
  });
}
