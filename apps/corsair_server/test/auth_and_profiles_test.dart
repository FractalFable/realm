import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_server/corsair_server.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test(
    'health, bootstrap, and corsair config return expected payloads',
    () async {
      final server = await openCorsairServer(
        postgres,
        resourceLabel: 'Surge',
        cardPackUrl: 'https://example.com/starter.json',
      );
      final browser = server.openBrowser();

      final (healthCode, healthBody) = await browser.getJson('/health');
      expect(healthCode, 200);
      expect(healthBody['status'], 'ok');
      expect(healthBody['service'], 'corsair_server');

      final (bootstrapCode, bootstrapBody) = await browser.getJson(
        '/api/v1/bootstrap',
      );
      expect(bootstrapCode, 200);
      expect(
        (bootstrapBody['branding']! as Map<String, Object?>)['name'],
        'Corsair',
      );

      final configRes = await browser.call(
        getCorsairConfig,
        const EmptyPayload(),
      );
      expect(configRes.isOk, isTrue);
      final config = configRes.valueOrNull!;
      expect(config.registrationMode, RegistrationMode.open);
      expect(config.resourceLabel, 'Surge');
      expect(
        '${config.toJson()}',
        isNot(contains('starter.json')),
        reason: 'the cards are only for players',
      );
    },
  );

  test(
    'players stay signed in for half a year, also without playing',
    () async {
      var now = DateTime.now();
      final server = await openCorsairServer(postgres, clock: () => now);
      final (browser, _) = await registerTestPlayer(
        server,
        email: 'ana@example.com',
        handle: 'Ana',
      );
      Future<String?> player() async => (await browser.call(
        resumeSession,
        const EmptyPayload(),
      )).valueOrNull!.session?.email;
      void expectLongCookies() => expect(
        [for (final cookie in browser.lastSetCookies) cookie.maxAge],
        [180 * 24 * 60 * 60, 180 * 24 * 60 * 60],
      );

      expectLongCookies();
      now = now.add(const Duration(days: 179));
      expect(await player(), 'ana@example.com');
      now = now.add(const Duration(days: 1));
      expect(await player(), isNull);

      await browser.call(
        signIn,
        const SignInRequest(email: 'ana@example.com', password: testPassword),
      );
      expectLongCookies();
      now = now.add(const Duration(days: 179));
      expect(await player(), 'ana@example.com');
    },
  );

  test('registering signs out whoever used the browser before', () async {
    final server = await openCorsairServer(postgres);
    final browser = server.openBrowser();
    Future<(String session, String device)> register(String name) async {
      final result = await browser.call(
        registerPlayer,
        RegisterPlayerRequest(
          email: '$name@example.com',
          password: testPassword,
          handle: name,
        ),
      );
      expect(result.valueOrNull?.email, '$name@example.com');
      String cookie(String name) => browser.lastSetCookies
          .singleWhere((cookie) => cookie.name == name)
          .value;
      return (
        cookie('__Secure-realm_session'),
        cookie('__Secure-realm_device'),
      );
    }

    final (first, device) = await register('ana');
    final (second, sameDevice) = await register('bor');
    expect(sameDevice, device);
    expect(await server.database.auth.resume(first), isNull);
    expect(
      (await server.database.auth.resume(second))?.details.email,
      'bor@example.com',
    );
  });

  test('handles have letters of any language, each only once', () async {
    final server = await openCorsairServer(postgres);
    final (browser, _) = await registerTestPlayer(
      server,
      email: 'spela@example.com',
      handle: 'Špela Žižić',
    );
    final (other, _) = await registerTestPlayer(
      server,
      email: 'boris@example.com',
      handle: 'Борис',
    );
    Future<ApiResult<PlayerProfileDto>> rename(
      TestBrowser browser,
      String handle,
    ) => browser.call(
      updateMyProfile,
      UpdateProfileRequest(handle: handle, avatarSeed: 1),
    );

    // In capital letters, with accents of their own, and in wide letters.
    for (final (index, same) in [
      'ŠPELA ŽIŽIĆ',
      's\u030cpela z\u030ciz\u030cic\u0301',
      'Špela Žiｚ\u030cić',
      'БОРИС',
    ].indexed) {
      final taken = await server.openBrowser().call(
        registerPlayer,
        RegisterPlayerRequest(
          email: 'same$index@example.com',
          password: testPassword,
          handle: same,
        ),
      );
      expect(taken.errorOrNull?.fieldErrors, {'handle': 'taken'}, reason: same);
    }
    final taken = await rename(other, 'špela žižić');
    expect(taken.errorOrNull?.fieldErrors, {'handle': 'taken'});

    // Without the accents it is another name.
    expect((await rename(other, 'Spela Zizic')).isOk, isTrue);
    final own = await rename(browser, 'ŠPELA ŽIŽIĆ');
    expect(own.valueOrNull?.handle, 'ŠPELA ŽIŽIĆ');
    final hidden = await rename(browser, 'Špela\u200b');
    expect(hidden.errorOrNull?.fieldErrors, {'handle': 'invalid'});

    final found = await server.database.access.remove('špela žižić');
    expect(found.valueOrNull?.email, 'spela@example.com');
  });

  test('open registration creates session cookies, enforces uniqueness, and validates passwords', () async {
    final server = await openCorsairServer(postgres);
    final browser = server.openBrowser();

    // Short password rejected.
    final tooShort = await browser.call(
      registerPlayer,
      const RegisterPlayerRequest(
        email: 'short@example.com',
        password: 'short',
        handle: 'ShortPass',
      ),
    );
    expect(tooShort.errorOrNull?.code, ApiErrorCode.validationFailed);
    expect(tooShort.errorOrNull?.fieldErrors['password'], 'tooShort');

    // Overlong password rejected.
    final tooLong = await browser.call(
      registerPlayer,
      RegisterPlayerRequest(
        email: 'long@example.com',
        password: 'a${'b1c2d3e4f5g6' * 12}',
        handle: 'LongPass',
      ),
    );
    expect(tooLong.errorOrNull?.code, ApiErrorCode.validationFailed);
    expect(tooLong.errorOrNull?.fieldErrors['password'], 'tooLong');

    // Successful registration sets HttpOnly, Secure, SameSite=Strict cookies.
    final ok = await browser.call(
      registerPlayer,
      const RegisterPlayerRequest(
        email: 'captain@example.com',
        password: testPassword,
        handle: 'CaptainVela',
      ),
    );
    expect(ok.isOk, isTrue);
    expect(ok.valueOrNull?.email, 'captain@example.com');
    expect(ok.valueOrNull?.role, AccountRole.member);

    final sessionCookie = browser.lastSetCookies.firstWhere(
      (c) => c.name == '__Secure-realm_session',
    );
    expect(sessionCookie.httpOnly, isTrue);
    expect(sessionCookie.secure, isTrue);
    expect(sessionCookie.sameSite?.name.toLowerCase(), 'strict');

    // Authenticated profile fetch works immediately with issued cookie.
    final profileRes = await browser.call(getMyProfile, const EmptyPayload());
    expect(profileRes.isOk, isTrue);
    expect(profileRes.valueOrNull?.handle, 'CaptainVela');
    expect(profileRes.valueOrNull?.mmrCasual, 1000);
    expect(profileRes.valueOrNull?.mmrRanked, 1000);

    // Duplicate email rejected.
    final dupEmail = await server.openBrowser().call(
      registerPlayer,
      const RegisterPlayerRequest(
        email: 'CAPTAIN@example.com',
        password: testPassword,
        handle: 'OtherHandle',
      ),
    );
    expect(dupEmail.errorOrNull?.code, ApiErrorCode.conflict);
    expect(dupEmail.errorOrNull?.fieldErrors['email'], 'taken');

    // Duplicate handle (case-insensitive) rejected and rolled back cleanly.
    final dupHandle = await server.openBrowser().call(
      registerPlayer,
      const RegisterPlayerRequest(
        email: 'second@example.com',
        password: testPassword,
        handle: 'captainvela',
      ),
    );
    expect(dupHandle.errorOrNull?.code, ApiErrorCode.conflict);
    expect(dupHandle.errorOrNull?.fieldErrors['handle'], 'taken');

    // Because handle conflict rolled back the accounts insert, second@example.com
    // can now register with a fresh handle.
    final secondOk = await server.openBrowser().call(
      registerPlayer,
      const RegisterPlayerRequest(
        email: 'second@example.com',
        password: testPassword,
        handle: 'NavigatorKAI',
      ),
    );
    expect(secondOk.isOk, isTrue);

    // Profile update validates handle uniqueness.
    final conflictUpdate = await browser.call(
      updateMyProfile,
      const UpdateProfileRequest(handle: 'navigatorkai', avatarSeed: 7),
    );
    expect(conflictUpdate.errorOrNull?.code, ApiErrorCode.conflict);

    final updated = await browser.call(
      updateMyProfile,
      const UpdateProfileRequest(handle: 'AdmiralVela', avatarSeed: 42),
    );
    expect(updated.isOk, isTrue);
    expect(updated.valueOrNull?.handle, 'AdmiralVela');
    expect(updated.valueOrNull?.avatarSeed, 42);
  });

  group('with an invite', () {
    RegisterPlayerRequest player(String name, String? code) =>
        RegisterPlayerRequest(
          email: '$name@example.com',
          password: testPassword,
          handle: name,
          inviteCode: code,
        );

    test('one player can register, once', () async {
      final server = await openCorsairServer(
        postgres,
        registrationMode: .inviteOnly,
      );
      final [invite, other] = await server.database.invites.create(count: 2);
      expect(invite.code, isNot(other.code));

      final first = await server.openBrowser().call(
        registerPlayer,
        player('First', ' ${invite.code} '),
      );
      expect(first.valueOrNull?.email, 'first@example.com');

      final second = await server.openBrowser().call(
        registerPlayer,
        player('Second', invite.code),
      );
      expect(second.errorOrNull?.code, ApiErrorCode.forbidden);
      expect(second.errorOrNull?.fieldErrors['inviteCode'], 'invalid');

      final withOther = await server.openBrowser().call(
        registerPlayer,
        player('Second', other.code),
      );
      expect(withOther.isOk, isTrue);
    });

    test('only one of two players at once can use it', () async {
      final server = await openCorsairServer(
        postgres,
        registrationMode: .inviteOnly,
      );
      final [invite] = await server.database.invites.create();
      final results = await Future.wait([
        for (final name in ['Left', 'Right'])
          server.openBrowser().call(registerPlayer, player(name, invite.code)),
      ]);
      expect(results.where((result) => result.isOk), hasLength(1));
      expect(
        [for (final result in results) ?result.errorOrNull?.code],
        [ApiErrorCode.forbidden],
      );
    });

    test('a refused registration keeps the invite', () async {
      final server = await openCorsairServer(
        postgres,
        registrationMode: .inviteOnly,
      );
      final [first, second] = await server.database.invites.create(count: 2);
      final browser = server.openBrowser();
      await browser.call(registerPlayer, player('Taken', first.code));

      final taken = await server.openBrowser().call(
        registerPlayer,
        player('Taken', second.code),
      );
      expect(taken.errorOrNull?.code, ApiErrorCode.conflict);
      final again = await server.openBrowser().call(
        registerPlayer,
        player('Free', second.code),
      );
      expect(again.isOk, isTrue);
    });

    test('nobody can register after it ends', () async {
      var now = DateTime.now();
      final server = await openCorsairServer(
        postgres,
        registrationMode: .inviteOnly,
        clock: () => now,
      );
      final [invite] = await server.database.invites.create();
      now = now.add(PlayerInviteRepository.inviteLife);
      final late = await server.openBrowser().call(
        registerPlayer,
        player('Late', invite.code),
      );
      expect(late.errorOrNull?.fieldErrors['inviteCode'], 'invalid');
    });

    test('the list has only invites that can still be used', () async {
      var now = DateTime.utc(2026, 1, 1, 12);
      final server = await openCorsairServer(
        postgres,
        registrationMode: .inviteOnly,
        clock: () => now,
      );
      final invites = server.database.invites;
      expect(await invites.list(), isEmpty);
      final [old] = await invites.create();
      now = now.add(const Duration(days: 1));
      final [used, left] = await invites.create(count: 2);
      expect((await invites.list()).first.id, old.id);
      await server.openBrowser().call(
        registerPlayer,
        player('Listed', used.code),
      );
      expect(
        [for (final invite in await invites.list()) invite.id],
        [old.id, left.id],
      );

      now = old.expiresAt;
      final [last] = await invites.list();
      expect(last.id, left.id);
      expect(last.createdAt, DateTime.utc(2026, 1, 2, 12));
      expect(last.expiresAt, left.expiresAt);
      expect(await invites.cancel(old.id), isFalse);
      expect(await invites.cancelAll(), 1);
    });

    test('nobody can register after it is cancelled', () async {
      final server = await openCorsairServer(
        postgres,
        registrationMode: .inviteOnly,
      );
      final invites = server.database.invites;
      final [byId, byCode, byLink, kept] = await invites.create(count: 4);
      final names = {
        byId.id.toUpperCase(): byId,
        ' ${byCode.code} ': byCode,
        'https://example.com/#/invite/${byLink.code}': byLink,
      };
      for (final MapEntry(key: name, value: invite) in names.entries) {
        expect(await invites.cancel(name), isTrue, reason: name);
        expect(await invites.cancel(name), isFalse, reason: name);
        final refused = await server.openBrowser().call(
          registerPlayer,
          player('Cancelled', invite.code),
        );
        expect(refused.errorOrNull?.fieldErrors['inviteCode'], 'invalid');
      }
      for (final wrong in ['', '%', '00', kept.id.substring(1)]) {
        expect(await invites.cancel(wrong), isFalse, reason: wrong);
      }
      final welcome = await server.openBrowser().call(
        registerPlayer,
        player('Welcome', kept.code),
      );
      expect(welcome.isOk, isTrue);
      expect(await invites.cancel(kept.id), isFalse);
    });

    test('a wrong code does not tell who has an account', () async {
      final server = await openCorsairServer(
        postgres,
        registrationMode: .inviteOnly,
      );
      final [invite] = await server.database.invites.create();
      await server.openBrowser().call(
        registerPlayer,
        player('Known', invite.code),
      );
      final known = await server.openBrowser().call(
        registerPlayer,
        player('Known', 'wrong'),
      );
      expect(known.errorOrNull?.code, ApiErrorCode.forbidden);
      expect(known.errorOrNull?.fieldErrors.keys, ['inviteCode']);
    });
  });

  test('inviteOnly mode refuses a player without an invite', () async {
    final server = await openCorsairServer(
      postgres,
      registrationMode: .inviteOnly,
    );
    final browser = server.openBrowser();

    final res = await browser.call(
      registerPlayer,
      const RegisterPlayerRequest(
        email: 'blocked@example.com',
        password: testPassword,
        handle: 'BlockedUser',
      ),
    );
    expect(res.errorOrNull?.code, ApiErrorCode.forbidden);
    expect(res.errorOrNull?.fieldErrors['inviteCode'], 'required');
  });

  group('passwords', () {
    const newPassword = 'quiet-anchor-meadow-7';
    Future<ApiErrorCode?> enter(
      RunningCorsairServer server,
      String password,
    ) async => (await server.openBrowser().call(
      signIn,
      SignInRequest(email: 'mara@example.com', password: password),
    )).errorOrNull?.code;

    test('a player changes theirs, which ends their other sessions', () async {
      final server = await openCorsairServer(postgres);
      final (here, _) = await registerTestPlayer(
        server,
        email: 'mara@example.com',
        handle: 'Mara',
      );
      final there = server.openBrowser();
      await there.call(
        signIn,
        const SignInRequest(email: 'mara@example.com', password: testPassword),
      );
      final wrong = await here.call(
        changePassword,
        const ChangePasswordRequest(
          currentPassword: 'not-the-password-9',
          newPassword: newPassword,
        ),
      );
      expect(wrong.errorOrNull?.fieldErrors, {'currentPassword': 'wrong'});
      final changed = await here.call(
        changePassword,
        const ChangePasswordRequest(
          currentPassword: testPassword,
          newPassword: newPassword,
        ),
      );
      expect(changed.isOk, isTrue);
      expect(
        (await here.call(getMyProfile, const EmptyPayload())).isOk,
        isTrue,
      );
      final other = await there.call(getMyProfile, const EmptyPayload());
      expect(other.errorOrNull?.code, ApiErrorCode.unauthorized);
      expect(await enter(server, testPassword), ApiErrorCode.unauthorized);
      expect(await enter(server, newPassword), isNull);
    });

    test('a link replaces a forgotten one, once, and in time', () async {
      var now = DateTime.now();
      final server = await openCorsairServer(postgres, clock: () => now);
      final resets = server.database.passwordResets;
      final (browser, account) = await registerTestPlayer(
        server,
        email: 'mara@example.com',
        handle: 'Mara-1',
      );
      // Others are not affected, not even with a similar name.
      final (neighbour, _) = await registerTestPlayer(
        server,
        email: 'mara-1@example.com',
        handle: 'Mara_1',
      );
      final first = (await resets.create(' MARA@example.com ')).valueOrNull!;
      expect(first.handle, 'Mara-1');
      final before = await browser.call(getMyProfile, const EmptyPayload());
      expect(before.errorOrNull?.code, ApiErrorCode.unauthorized);
      expect(await enter(server, testPassword), ApiErrorCode.unauthorized);

      final second = (await resets.create('mara-1')).valueOrNull!;
      expect(second.email, 'mara@example.com');
      final third = (await resets.create('MARA-1')).valueOrNull!;
      Future<ApiResult<SessionDto>> use(String token, String password) =>
          browser.call(
            acceptInvite,
            AcceptInviteRequest(token: token, password: password),
          );
      for (final old in [first, second]) {
        final ended = await use(old.token, newPassword);
        expect(ended.errorOrNull?.code, ApiErrorCode.notFound);
      }
      final common = await use(third.token, 'mara@example.com');
      expect(common.errorOrNull?.fieldErrors, {'password': 'tooCommon'});
      final session = (await use(third.token, newPassword)).valueOrNull!;
      expect(session.accountId, account.accountId);
      final profile = await browser.call(getMyProfile, const EmptyPayload());
      expect(profile.valueOrNull?.handle, 'Mara-1');
      expect(
        (await use(third.token, newPassword)).errorOrNull?.code,
        ApiErrorCode.notFound,
      );

      final other = await neighbour.call(getMyProfile, const EmptyPayload());
      expect(other.valueOrNull?.handle, 'Mara_1');

      final late = (await resets.create('Mara-1')).valueOrNull!;
      now = late.expiresAt;
      expect(
        (await use(late.token, testPassword)).errorOrNull?.code,
        ApiErrorCode.notFound,
      );
    });

    test('there is no link for an unknown player or an admin', () async {
      final server = await openCorsairServer(postgres);
      final resets = server.database.passwordResets;
      final setup = (await server.database.auth.newSetupToken())!;
      await server.openBrowser().call(
        completeSetup,
        CompleteSetupRequest(
          token: setup,
          email: 'owner@example.com',
          password: testPassword,
        ),
      );
      for (final (who, code) in [
        ('', ApiErrorCode.notFound),
        ('%', ApiErrorCode.notFound),
        ('nobody@example.com', ApiErrorCode.notFound),
        ('owner@example.com', ApiErrorCode.conflict),
      ]) {
        expect((await resets.create(who)).errorOrNull?.code, code, reason: who);
      }
      final admin = await server.openBrowser().call(
        signIn,
        const SignInRequest(email: 'owner@example.com', password: testPassword),
      );
      expect(admin.isOk, isTrue);
    });
  });
}
