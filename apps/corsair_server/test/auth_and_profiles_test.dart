import 'package:corsair_protocol/corsair_protocol.dart';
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
      expect(config.cardPackUrl, 'https://example.com/starter.json');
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

  test('inviteOnly mode refuses open player registration with 403', () async {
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
  });
}
