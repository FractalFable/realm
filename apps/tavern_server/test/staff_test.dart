import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart' show Pool;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:relic/relic.dart' hide Result, SameSite;
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

const _password = 'kava ob petih';
const _none = EmptyPayload();

/// A browser with its own cookies.
class _Browser(final int _port) {
  final HttpClient _client = HttpClient();
  final Map<String, String> _cookies = {};

  Future<ApiResult<Res>> call<Req, Res>(
    Endpoint<Req, Res> endpoint,
    Req body,
  ) async {
    final request = await _client.open(
      endpoint.method.wireName,
      '127.0.0.1',
      _port,
      endpoint.path,
    );
    request.headers.set('sec-fetch-site', 'same-origin');
    request.headers.set(
      'cookie',
      _cookies.entries.map((e) => '${e.key}=${e.value}').join('; '),
    );
    if (endpoint.method != .get) {
      request.add(utf8.encode(jsonEncode(endpoint.encodeRequest(body))));
    }
    final response = await request.close();
    for (final cookie in response.cookies) {
      _cookies[cookie.name] = cookie.value;
    }
    final json =
        jsonDecode(await utf8.decodeStream(response)) as Map<String, Object?>;
    return response.statusCode == 200
        ? Ok(endpoint.decodeResponse(json))
        : Err(ApiError.fromJson(json));
  }

  void close() => _client.close(force: true);
}

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late Pool<void> pool;
  late _Browser Function() open;
  late _Browser boss;
  late String bossId;
  setUp(() async {
    final url = postgres.url(await postgres.createDatabase());
    final database = (await TavernDatabase.open(
      {'DATABASE_URL': url},
      defaultMigrations: Directory('migrations'),
      defaultAuthMigrations: Directory('../../packages/realm_auth/migrations'),
    ))!;
    pool = openDatabase(url);
    final app = createTavernServerApp(staff: database.staff);
    final server = await app.serve(
      address: InternetAddress.loopbackIPv4,
      port: 0,
    );
    addTearDown(() async {
      await app.close();
      await pool.close();
      await database.close();
    });
    open = () {
      final browser = _Browser(server.port);
      addTearDown(browser.close);
      return browser;
    };
    boss = open();
    final setup = await boss.call(
      completeSetup,
      CompleteSetupRequest(
        token: (await database.auth.newSetupToken())!,
        email: 'boss@example.com',
        password: _password,
      ),
    );
    bossId = setup.valueOrNull!.accountId;
    await boss.call(
      confirmPassword,
      const ConfirmPasswordRequest(password: _password),
    );
  });

  ApiErrorCode? code(ApiResult<Object?> result) => result.errorOrNull?.code;
  Future<StaffInviteDto> add(String name) async {
    final email = '${name.toLowerCase()}@example.com';
    final result = await boss.call(
      addStaff,
      AddStaffRequest(displayName: ' $name ', email: email, role: .member),
    );
    return result.valueOrNull!;
  }

  test(
    'an admin adds someone, who then signs in and sees their name',
    () async {
      final invite = await add('Ana');
      final ana = open();
      final accepted = await ana.call(
        acceptInvite,
        AcceptInviteRequest(token: invite.token, password: _password),
      );
      expect(accepted.isOk, isTrue);
      final me = (await ana.call(getMyProfile, _none)).valueOrNull!;
      expect(
        me,
        StaffMemberDto(
          accountId: invite.accountId,
          displayName: 'Ana',
          email: 'ana@example.com',
          role: .member,
          status: .active,
        ),
      );
    },
  );

  test('the list shows everyone by name, with their status', () async {
    final zala = await add('Zala');
    await add('ana');
    final crt = await add('Bor');
    await boss.call(
      updateStaff,
      UpdateStaffRequest.rename(crt.accountId, 'Črt'),
    );
    await boss.call(
      updateStaff,
      UpdateStaffRequest.setDisabled(zala.accountId, isDisabled: true),
    );
    await boss.call(setIdleLimit, const IdleLimitRequest(45));
    final list = (await boss.call(getStaff, _none)).valueOrNull!;
    expect(list.idleMinutes, 45);
    expect(
      [for (final member in list.members) (member.label, member.status)],
      [
        ('ana', StaffStatus.invited),
        ('boss@example.com', StaffStatus.active),
        ('Črt', StaffStatus.invited),
        ('Zala', StaffStatus.disabled),
      ],
    );
  });

  test('only an admin who confirmed the password gets in', () async {
    final invite = await add('Ana');
    final member = open();
    await member.call(
      acceptInvite,
      AcceptInviteRequest(token: invite.token, password: _password),
    );
    final unconfirmed = open();
    await unconfirmed.call(
      signIn,
      const SignInRequest(email: 'boss@example.com', password: _password),
    );
    for (final (browser, expected) in [
      (open(), ApiErrorCode.unauthorized),
      (member, ApiErrorCode.forbidden),
      (unconfirmed, ApiErrorCode.forbidden),
    ]) {
      final results = [
        await browser.call(getStaff, _none),
        await browser.call(
          addStaff,
          const AddStaffRequest(
            displayName: 'X',
            email: 'x@example.com',
            role: .admin,
          ),
        ),
        await browser.call(
          updateStaff,
          UpdateStaffRequest.setRole(invite.accountId, .admin),
        ),
        await browser.call(inviteStaffAgain, StaffIdRequest(bossId)),
        await browser.call(setIdleLimit, const IdleLimitRequest(5)),
      ];
      expect(results.map(code), everyElement(expected));
    }
    final list = (await boss.call(getStaff, _none)).valueOrNull!;
    expect((list.members.length, list.idleMinutes), (2, 30));
    expect(list.members.first.role, AccountRole.member);
  });

  test('changes one thing at a time', () async {
    final ana = (await add('Ana')).accountId;
    Future<ApiResult<StaffMemberDto>> update(UpdateStaffRequest request) =>
        boss.call(updateStaff, request);
    final renamed = await update(.rename(ana, ' Ana N. '));
    expect(renamed.valueOrNull!.displayName, 'Ana N.');
    final promoted = await update(.setRole(ana, .admin));
    expect(promoted.valueOrNull, renamed.valueOrNull!.copyWith(role: .admin));
    // The admin from the setup link has no name yet.
    expect((await update(.rename(bossId, 'Boss'))).valueOrNull!.label, 'Boss');
  });

  test('a new link ends the old one', () async {
    final first = await add('Ana');
    final second = (await boss.call(
      inviteStaffAgain,
      StaffIdRequest(first.accountId),
    )).valueOrNull!;
    Future<ApiResult<SessionDto>> accept(StaffInviteDto invite) => open().call(
      acceptInvite,
      AcceptInviteRequest(token: invite.token, password: _password),
    );
    expect(code(await accept(first)), ApiErrorCode.notFound);
    expect((await accept(second)).isOk, isTrue);
  });

  test('says what is wrong', () async {
    await add('Ana');
    for (final (name, email, error) in [
      (' ', 'bor@example.com', {'displayName': 'invalid'}),
      ('Bor', 'bor', {'email': 'invalid'}),
      ('Bor', 'Ana@example.com', {'email': 'taken'}),
    ]) {
      final result = await boss.call(
        addStaff,
        AddStaffRequest(displayName: name, email: email, role: .member),
      );
      expect(result.errorOrNull!.fieldErrors, error);
    }
    final blank = await boss.call(
      updateStaff,
      UpdateStaffRequest.rename(bossId, ''),
    );
    expect(blank.errorOrNull!.fieldErrors, {'displayName': 'invalid'});
    for (final id in ['x', '\u0000', '00000000-0000-0000-0000-000000000000']) {
      final nobody = await boss.call(
        updateStaff,
        UpdateStaffRequest.rename(id, 'Bor'),
      );
      expect(code(nobody), ApiErrorCode.notFound);
    }
    final last = await boss.call(
      updateStaff,
      UpdateStaffRequest.setRole(bossId, .member),
    );
    expect(code(last), ApiErrorCode.conflict);
    final idle = await boss.call(setIdleLimit, const IdleLimitRequest(4));
    expect(code(idle), ApiErrorCode.validationFailed);
    final profiles = await pool.execute('SELECT 1 FROM staff_profiles');
    expect(profiles, hasLength(1));
  });
}
