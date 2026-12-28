import 'dart:typed_data';

import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:test/test.dart';

import 'test_database.dart';

Uint8List _hash(int fill) => Uint8List(32)..fillRange(0, 32, fill);

void main() {
  final database = useDatabase();
  final start = DateTime.utc(2030);
  late AuthRepository repository;
  setUp(() => repository = AuthRepository(database()));

  Future<bool> begin(Account account, int session, {DateTime? at}) =>
      repository.createSession(
        account,
        idHash: _hash(session),
        deviceHash: _hash(100 + session),
        now: at ?? start,
        expiresAt: (at ?? start).add(const Duration(hours: 12)),
        deviceExpiresAt: (at ?? start).add(const Duration(days: 180)),
      );
  Future<SessionDto?> use(
    int session,
    Duration after, {
    bool asAdmin = false,
    bool inBackground = false,
  }) => repository.useSession(
    _hash(session),
    start.add(after),
    asAdmin: asAdmin,
    inBackground: inBackground,
  );
  Future<void> sql(String statement) => database().execute(statement);

  test('finds accounts by address and by id', () async {
    final ana = await addAccount(database(), role: 'admin');
    final bor = await addAccount(
      database(),
      email: 'bor@example.com',
      password: null,
    );
    expect((ana.role, ana.isDisabled), (AccountRole.admin, false));
    expect((bor.role, bor.passwordHash), (AccountRole.member, null));
    expect((await repository.findById(bor.id))!.email, 'bor@example.com');
    expect(await repository.findByEmail('cene@example.com'), isNull);
    await sql('UPDATE accounts SET disabled_at = now()');
    expect((await repository.findById(ana.id))!.isDisabled, isTrue);
  });

  test('a session ends after its idle time, and use extends it', () async {
    final ana = await addAccount(database());
    await begin(ana, 1);
    expect(await use(2, Duration.zero), isNull);
    for (final minutes in [29, 58, 87]) {
      final session = await use(1, Duration(minutes: minutes));
      expect(session?.accountId, ana.id, reason: '$minutes');
      expect(session?.idleMinutes, 30);
    }
    expect(await use(1, const Duration(minutes: 117)), isNull);

    await sql('INSERT INTO auth_settings (idle_minutes) VALUES (60)');
    expect((await use(1, const Duration(minutes: 117)))?.idleMinutes, 60);
  });

  test('an app can set an idle time that the admin cannot change', () async {
    repository = AuthRepository(database(), idleLimit: const Duration(days: 9));
    await sql('INSERT INTO auth_settings (idle_minutes) VALUES (60)');
    await repository.createSession(
      await addAccount(database()),
      idHash: _hash(1),
      deviceHash: _hash(101),
      now: start,
      expiresAt: start.add(const Duration(days: 30)),
      deviceExpiresAt: start.add(const Duration(days: 30)),
    );
    for (final inBackground in [true, false]) {
      final session = await use(
        1,
        const Duration(days: 8),
        inBackground: inBackground,
      );
      expect(session?.idleMinutes, 9 * 24 * 60);
    }
    expect(await use(1, const Duration(days: 17)), isNull);
  });

  test('a session ends after 12 hours, however much it is used', () async {
    await begin(await addAccount(database()), 1);
    for (var minutes = 0; minutes < 12 * 60; minutes += 20) {
      expect(await use(1, Duration(minutes: minutes)), isNotNull);
    }
    expect(await use(1, const Duration(hours: 12)), isNull);
  });

  test('a disabled account has no sessions', () async {
    final ana = await addAccount(database());
    await begin(ana, 1);
    await sql('UPDATE accounts SET disabled_at = now()');
    expect(await use(1, Duration.zero), isNull);
    expect(await begin(ana, 2), isFalse);
  });

  test('no session starts with a password that was just replaced', () async {
    final before = await addAccount(database());
    await sql(r"UPDATE accounts SET password_hash = '$argon2id$new'");
    expect(await begin(before, 1), isFalse);
    await sql('UPDATE accounts SET password_hash = NULL');
    expect(await begin(before, 1), isFalse);
    expect(
      await begin((await repository.findByEmail('ana@example.com'))!, 1),
      isFalse,
    );
    final left = await database().execute(
      'SELECT (SELECT count(*) FROM sessions), '
      '(SELECT count(*) FROM known_devices)',
    );
    expect(left.single, [0, 0]);
  });

  test('a confirmed password counts for admins, for a while', () async {
    final ana = await addAccount(database(), role: 'admin');
    await begin(ana, 1);
    await sql('INSERT INTO auth_settings (idle_minutes) VALUES (120)');
    Future<bool> elevated(int minutes, {bool asAdmin = false}) async =>
        (await use(
          1,
          Duration(minutes: minutes),
          asAdmin: asAdmin,
        ))!.isElevated;

    expect(await elevated(0), isFalse);
    expect(await repository.elevate(_hash(1), 'other', start), isFalse);
    expect(await elevated(0, asAdmin: true), isFalse);
    expect(
      await repository.elevate(_hash(1), ana.passwordHash!, start),
      isTrue,
    );
    expect(await elevated(20, asAdmin: true), isTrue);
    // Only admin actions extend it.
    expect(await elevated(49), isTrue);
    expect(await elevated(50), isFalse);
    expect(await elevated(50, asAdmin: true), isFalse);

    await repository.elevate(_hash(1), ana.passwordHash!, start);
    for (var minutes = 0; minutes < 8 * 60; minutes += 20) {
      expect(await elevated(minutes, asAdmin: true), isTrue);
    }
    expect(await elevated(8 * 60, asAdmin: true), isFalse);
  });

  test('a member is never elevated', () async {
    final bor = await addAccount(database());
    await begin(bor, 1);
    expect(
      await repository.elevate(_hash(1), bor.passwordHash!, start),
      isFalse,
    );
    // Not even with a leftover from when they were an admin.
    await sql(
      'UPDATE sessions SET elevated_at = last_used_at, '
      'elevated_last_used_at = last_used_at',
    );
    expect((await use(1, Duration.zero))!.isElevated, isFalse);
  });

  test('a new password ends the other sessions of that account', () async {
    final ana = await addAccount(database());
    final bor = await addAccount(database(), email: 'bor@example.com');
    await begin(ana, 1);
    await begin(ana, 2);
    await begin(bor, 3);
    Future<bool> change(String from) => repository.changePassword(
      ana.id,
      from: from,
      to: r'$argon2id$new',
      keep: _hash(1),
    );
    expect(await change(r'$argon2id$wrong'), isFalse);
    expect(await use(2, Duration.zero), isNotNull);
    expect(await change(ana.passwordHash!), isTrue);
    expect(await use(1, Duration.zero), isNotNull);
    expect(await use(2, Duration.zero), isNull);
    expect(await use(3, Duration.zero), isNotNull);
    expect(await change(ana.passwordHash!), isFalse);

    await repository.updateHash(ana.id, ana.passwordHash!, r'$argon2id$old');
    final now = await repository.findById(ana.id);
    expect(now!.passwordHash, r'$argon2id$new');
  });

  test('signing out ends that session only', () async {
    final ana = await addAccount(database());
    await begin(ana, 1);
    await begin(ana, 2);
    await repository.endSession(_hash(1));
    await repository.endSession(_hash(1));
    expect(await use(1, Duration.zero), isNull);
    expect(await use(2, Duration.zero), isNotNull);
  });

  test('what the app asks by itself does not extend a session', () async {
    await begin(await addAccount(database()), 1);
    Future<SessionDto?> ask(int minutes) =>
        use(1, Duration(minutes: minutes), inBackground: true);
    expect(await ask(20), isNotNull);
    expect(await ask(29), isNotNull);
    expect(await ask(30), isNull);
  });

  test('what the app asks by itself waits for nothing else', () async {
    await begin(await addAccount(database(), role: 'admin'), 1);
    await sql(
      "UPDATE sessions SET elevated_at = '2030-01-01Z', "
      "elevated_last_used_at = '2030-01-01Z'",
    );
    final used = (await use(1, Duration.zero))!;
    expect(used.isElevated, isTrue);
    await database().runTx((tx) async {
      await tx.execute('SELECT 1 FROM sessions FOR UPDATE');
      final asked = use(1, const Duration(minutes: 1), inBackground: true);
      // It says the same as an action of the person.
      expect(await asked.timeout(const Duration(seconds: 5)), used);
    });
  });

  test('what the app asks by itself ends with the account', () async {
    await begin(await addAccount(database()), 1);
    await sql('UPDATE accounts SET disabled_at = now()');
    expect(await use(1, Duration.zero, inBackground: true), isNull);
  });

  test('a browser is known to those who used it, for 180 days', () async {
    final ana = await addAccount(database());
    final bor = await addAccount(database(), email: 'bor@example.com');
    Future<bool> signIn(Account account, int session, int day) {
      final now = start.add(Duration(days: day));
      return repository.createSession(
        account,
        idHash: _hash(session),
        deviceHash: _hash(100),
        now: now,
        expiresAt: now.add(const Duration(hours: 12)),
        deviceExpiresAt: now.add(const Duration(days: 180)),
      );
    }

    Future<Set<String>> known(int day, {int device = 100}) => repository
        .accountsOnDevice(_hash(device), start.add(Duration(days: day)));

    expect(await known(0), isEmpty);
    await signIn(ana, 1, 0);
    await signIn(bor, 2, 10);
    expect(await known(10), {ana.id, bor.id});
    expect(await known(10, device: 99), isEmpty);
    expect(await known(180), {bor.id});
    // Signing in again starts the time over, and clears what has expired.
    await signIn(bor, 3, 185);
    expect(await known(364), {bor.id});
    final rows = await database().execute('SELECT 1 FROM known_devices');
    expect(rows, hasLength(1));
  });
}
