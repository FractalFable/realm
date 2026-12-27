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
}
