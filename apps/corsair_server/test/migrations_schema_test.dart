import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_server/corsair_server.dart';
import 'package:corsair_server/src/auth/player_lookup.dart';
import 'package:postgres/postgres.dart' hide Endpoint;
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

final _migrations = Directory('migrations');
final _authMigrations = Directory('../../packages/realm_auth/migrations');

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test('all migrations together match schema.sql', () async {
    final migrated = await postgres.createDatabase();
    final written = await postgres.createDatabase();
    final pools = [
      openDatabase(postgres.url(migrated)),
      openDatabase(postgres.url(written)),
    ];
    await migrate(pools.first, [
      authMigrations(_authMigrations),
      MigrationSource.fromDirectory('corsair', _migrations),
    ]);
    await pools.last.executeAll(File('schema.sql').readAsStringSync());
    for (final pool in pools) {
      await pool.close();
    }
    expect(
      await postgres.dumpSchema(written),
      await postgres.dumpSchema(migrated),
      reason: 'Update schema.sql together with the migrations.',
    );
  });

  test(
    'matches from before stay, and new ones can end by the time limit',
    () async {
      final before = Directory.systemTemp.createTempSync('corsair_migrations_');
      addTearDown(() => before.deleteSync(recursive: true));
      for (final file in _migrations.listSync().whereType<File>()) {
        final name = file.uri.pathSegments.last;
        if (name.compareTo('0009') < 0) {
          file.copySync('${before.path}/$name');
        }
      }
      final pool = openDatabase(postgres.url(await postgres.createDatabase()));
      addTearDown(pool.close);
      Future<void> migrateTo(Directory directory) => migrate(pool, [
        authMigrations(_authMigrations),
        MigrationSource.fromDirectory('corsair', directory),
      ]);
      Future<void> insert(String reason) => pool.execute('''
INSERT INTO matches (mode, p1_account_id, p2_account_id, seed, pack_version,
  p1_deck_jsonb, p2_deck_jsonb, status, winner_seat, end_reason)
SELECT 'casual', a.id, a.id, 1, '1', '{}', '{}', 'finished', 'p1', '$reason'
FROM accounts a''');

      await migrateTo(before);
      await pool.execute(
        "INSERT INTO accounts (email, role) VALUES ('a@example.com', 'member')",
      );
      await insert('deckOut');
      await expectLater(insert('timeLimit'), throwsA(isA<ServerException>()));

      await migrateTo(_migrations);
      for (final reason in EndReason.values) {
        await insert(reason.name);
      }
      await expectLater(insert('luck'), throwsA(isA<ServerException>()));
      final rows = await pool.execute(
        "SELECT count(*) FROM matches WHERE end_reason = 'deckOut'",
      );
      expect(rows.single.single, 2);
    },
  );

  test('rooms and matches from before the coach allow it', () async {
    final before = Directory.systemTemp.createTempSync('corsair_migrations_');
    addTearDown(() => before.deleteSync(recursive: true));
    for (final file in _migrations.listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0011') < 0) {
        file.copySync('${before.path}/$name');
      }
    }
    final pool = openDatabase(postgres.url(await postgres.createDatabase()));
    addTearDown(pool.close);
    Future<void> migrateTo(Directory directory) => migrate(pool, [
      authMigrations(_authMigrations),
      MigrationSource.fromDirectory('corsair', directory),
    ]);
    // As a server that does not know the column does it.
    Future<void> insert(String code) async {
      await pool.execute('''
INSERT INTO rooms (code, title, visibility, status, host_account_id,
  host_deck_jsonb)
SELECT '$code', 'Room', 'publicRoom', 'waiting', id, '{}' FROM accounts''');
      await pool.execute('''
INSERT INTO matches (mode, p1_account_id, p2_account_id, seed, pack_version,
  p1_deck_jsonb, p2_deck_jsonb, status)
SELECT 'room', id, id, 1, '1', '{}', '{}', 'active' FROM accounts''');
    }

    await migrateTo(before);
    await pool.execute(
      "INSERT INTO accounts (email, role) VALUES ('a@example.com', 'member')",
    );
    await insert('AAAAAA');
    await migrateTo(_migrations);
    await insert('BBBBBB');
    for (final table in ['rooms', 'matches']) {
      final rows = await pool.execute('SELECT allow_coach FROM $table');
      expect(rows.map((row) => row.single), [true, true]);
    }
  });

  test('matches from before the online arena stay', () async {
    final before = Directory.systemTemp.createTempSync('corsair_migrations_');
    addTearDown(() => before.deleteSync(recursive: true));
    for (final file in _migrations.listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0012') < 0) {
        file.copySync('${before.path}/$name');
      }
    }
    final pool = openDatabase(postgres.url(await postgres.createDatabase()));
    addTearDown(pool.close);
    Future<void> migrateTo(Directory directory) => migrate(pool, [
      authMigrations(_authMigrations),
      MigrationSource.fromDirectory('corsair', directory),
    ]);
    Future<void> insert(String mode) => pool.execute('''
INSERT INTO matches (mode, p1_account_id, p2_account_id, seed, pack_version,
  p1_deck_jsonb, p2_deck_jsonb, status)
SELECT '$mode', id, id, 1, '1', '{}', '{}', 'active' FROM accounts''');

    await migrateTo(before);
    await pool.execute(
      "INSERT INTO accounts (email, role) VALUES ('a@example.com', 'member')",
    );
    await insert('ranked');
    await expectLater(insert('arena'), throwsA(isA<ServerException>()));
    await migrateTo(_migrations);
    for (final mode in ['room', 'casual', 'ranked', 'arena']) {
      await insert(mode);
    }
    await expectLater(insert('other'), throwsA(isA<ServerException>()));
    final rows = await pool.execute('SELECT count(*) FROM matches');
    expect(rows.single.single, 5);
  });

  test(
    'matches from before players chose every target do not ask for it',
    () async {
      final before = Directory.systemTemp.createTempSync('corsair_migrations_');
      addTearDown(() => before.deleteSync(recursive: true));
      for (final file in _migrations.listSync().whereType<File>()) {
        final name = file.uri.pathSegments.last;
        if (name.compareTo('0014') < 0) {
          file.copySync('${before.path}/$name');
        }
      }
      final pool = openDatabase(postgres.url(await postgres.createDatabase()));
      addTearDown(pool.close);
      Future<void> migrateTo(Directory directory) => migrate(pool, [
        authMigrations(_authMigrations),
        MigrationSource.fromDirectory('corsair', directory),
      ]);
      // As a server that does not know the column does it.
      Future<void> insert() => pool.execute('''
INSERT INTO matches (mode, p1_account_id, p2_account_id, seed, pack_version,
  p1_deck_jsonb, p2_deck_jsonb, status)
SELECT 'room', id, id, 1, '1', '{}', '{}', 'active' FROM accounts''');

      await migrateTo(before);
      await pool.execute(
        "INSERT INTO accounts (email, role) VALUES ('a@example.com', 'member')",
      );
      await insert();
      await migrateTo(_migrations);
      await insert();
      final rows = await pool.execute(
        'SELECT players_choose, players_place, players_place_at_once, '
        'players_order, one_end, makes_room FROM matches',
      );
      expect(rows, [
        [false, false, false, false, false, false],
        [false, false, false, false, false, false],
      ]);
    },
  );

  test('players from before keep their handles, which are found', () async {
    final before = Directory.systemTemp.createTempSync('corsair_migrations_');
    addTearDown(() => before.deleteSync(recursive: true));
    for (final file in _migrations.listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0013') < 0) {
        file.copySync('${before.path}/$name');
      }
    }
    final pool = openDatabase(postgres.url(await postgres.createDatabase()));
    addTearDown(pool.close);
    Future<void> migrateTo(Directory directory) => migrate(pool, [
      authMigrations(_authMigrations),
      MigrationSource.fromDirectory('corsair', directory),
    ]);

    await migrateTo(before);
    await pool.execute(
      "INSERT INTO accounts (email, role) VALUES ('a@example.com', 'member')",
    );
    await pool.execute('''
INSERT INTO player_profiles (account_id, handle)
SELECT id, 'Ana_1' FROM accounts''');
    await migrateTo(_migrations);
    final found = await findPlayer(pool, 'ANA_1');
    expect(found.valueOrNull?.handle, 'Ana_1');

    // The index holds just what the server compares.
    final plan = await pool.runTx((tx) async {
      await tx.execute('SET LOCAL enable_seqscan = off');
      return await tx.execute(
        'EXPLAIN SELECT 1 FROM player_profiles '
        "WHERE ${handleKey('handle')} = ${handleKey("'x'")}",
      );
    });
    expect('$plan', contains('player_profiles_handle_key_idx'));
  });

  test('rooms and tournaments from before the formats allow every deck', () async {
    final before = Directory.systemTemp.createTempSync('corsair_migrations_');
    addTearDown(() => before.deleteSync(recursive: true));
    for (final file in _migrations.listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0022') < 0) {
        file.copySync('${before.path}/$name');
      }
    }
    final pool = openDatabase(postgres.url(await postgres.createDatabase()));
    addTearDown(pool.close);
    Future<void> migrateTo(Directory directory) => migrate(pool, [
      authMigrations(_authMigrations),
      MigrationSource.fromDirectory('corsair', directory),
    ]);
    await migrateTo(before);
    await pool.executeAll('''
INSERT INTO accounts (email, role) VALUES ('a@example.com', 'member');
INSERT INTO rooms (code, title, visibility, status, host_account_id,
  host_deck_jsonb)
SELECT 'ABCDEF', 'Old', 'publicRoom', 'waiting', id, '{}' FROM accounts;
INSERT INTO tournaments (name, status, host_account_id)
SELECT 'Old', 'signUp', id FROM accounts;''');
    await migrateTo(_migrations);
    final rows = await pool.execute(
      'SELECT format_id FROM rooms UNION ALL SELECT format_id FROM tournaments',
    );
    expect(rows, [
      [null],
      [null],
    ]);
  });

  test('CorsairServerConfig parses defaults and validates values', () {
    final defaults = CorsairServerConfig.fromEnvironment(const {});
    expect(defaults.registrationMode, RegistrationMode.open);
    expect(defaults.resourceLabel, 'Energy');
    expect(defaults.cardPackUrl, isNull);
    expect(defaults.turnLimit, const Duration(minutes: 4));
    expect(defaults.trustProxy, isFalse);
    expect(defaults.port, 8080);
    expect(defaults.host, '127.0.0.1');

    final custom = CorsairServerConfig.fromEnvironment(const {
      'CORSAIR_REGISTRATION_MODE': 'inviteOnly',
      'CORSAIR_RESOURCE_LABEL': 'Power',
      'CORSAIR_CARD_PACK_URL': 'https://example.com/pack.json',
      'PUBLIC_URL': 'https://example.com',
      'CORSAIR_TURN_MINUTES': '10',
      'TRUST_PROXY': 'true',
      'PORT': '9090',
      'HOST': '0.0.0.0',
    });
    expect(custom.registrationMode, RegistrationMode.inviteOnly);
    expect(custom.resourceLabel, 'Power');
    expect(custom.cardPackUrl, 'https://example.com/pack.json');
    expect(custom.publicUrl, Uri.parse('https://example.com'));
    expect(custom.turnLimit, const Duration(minutes: 10));
    expect(custom.trustProxy, isTrue);
    expect(custom.port, 9090);
    expect(custom.host, '0.0.0.0');

    expect(
      () => CorsairServerConfig.fromEnvironment(const {
        'CORSAIR_REGISTRATION_MODE': 'unknown',
      }),
      throwsStateError,
    );
    expect(
      CorsairServerConfig.fromEnvironment(const {'CORSAIR_TURN_MINUTES': '0'})
          .turnLimit,
      isNull,
    );
    for (final minutes in ['-1', '61', '2.5', 'long']) {
      expect(
        () => CorsairServerConfig.fromEnvironment({
          'CORSAIR_TURN_MINUTES': minutes,
        }),
        throwsStateError,
      );
    }
    expect(
      () => CorsairServerConfig.fromEnvironment(const {'PORT': '99999'}),
      throwsStateError,
    );
    expect(
      () => CorsairServerConfig.fromEnvironment(const {
        'PUBLIC_URL': 'https://example.com/nested/path',
      }),
      throwsStateError,
    );
  });
}
