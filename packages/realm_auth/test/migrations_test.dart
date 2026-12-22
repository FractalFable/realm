import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

const _hash = r"'$argon2id$v=19$m=8,t=1,p=1$c2FsdA$aGFzaA'";
const _account = "(SELECT id FROM accounts WHERE email = 'ana@example.com')";
String _bytes(int fill, [int length = 32]) =>
    "decode(repeat('0$fill', $length), 'hex')";

void main() {
  late TestPostgres postgres;
  late Pool<void> pool;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());
  setUp(() async {
    pool = await postgres.openEmptyDatabase();
    await migrate(pool, [authMigrations(Directory('migrations'))]);
    await pool.execute(
      "INSERT INTO accounts (email, role) VALUES ('ana@example.com', 'admin')",
    );
  });
  tearDown(() => pool.close());

  Future<void> refuses(String sql) => expectLater(
    pool.execute(sql),
    throwsA(isA<ServerException>()),
    reason: sql,
  );
  Future<Object?> count(String table) async =>
      (await pool.execute('SELECT count(*) FROM $table')).single.single;

  test('one address is one account', () async {
    for (final email in [
      ...['ana@example.com', 'Ana@example.com', 'ana@Example.com', ''],
      ...['ana', '@example.com', 'ana@', 'a@b@c', 'a b@example.com'],
      ...['ana@example.com ', 'ana@example.com\n', 'žana@example.com'],
      '${'a' * 243}@example.com',
    ]) {
      await refuses(
        "INSERT INTO accounts (email, role) VALUES ('$email', 'member')",
      );
    }
    await pool.execute(
      'INSERT INTO accounts (email, role, password_hash) VALUES '
      "('${'a' * 242}@example.com', 'member', $_hash), "
      "('o''neil+bar_[1]{x}~@example.com', 'member', NULL)",
    );
    expect(await count('accounts'), 3);
  });

  test('roles and password hashes have to be known kinds', () async {
    await refuses("UPDATE accounts SET role = 'owner'");
    await refuses("UPDATE accounts SET password_hash = 'plain text'");
    await refuses("UPDATE accounts SET password_hash = ''");
    await pool.execute('UPDATE accounts SET password_hash = $_hash');
  });

  test('sessions hold a hash and end with their account', () async {
    String insert(String id, {String ends = "now() + '1h'", String? more}) =>
        'INSERT INTO sessions VALUES '
        '($id, $_account, now(), now(), $ends, ${more ?? 'NULL, NULL'})';
    await refuses(insert(_bytes(1, 16)));
    await refuses(insert(_bytes(1), ends: 'now()'));
    await refuses(insert(_bytes(1), more: 'now(), NULL'));
    await refuses(insert(_bytes(1), more: 'NULL, now()'));
    await pool.execute(insert(_bytes(1)));
    await refuses(insert(_bytes(1)));
    await pool.execute(insert(_bytes(2), more: 'now(), now()'));
    await pool.execute('DELETE FROM accounts');
    expect(await count('sessions'), 0);
  });

  test('a shared browser is known to several accounts', () async {
    String insert(String hash, [String account = _account]) =>
        'INSERT INTO known_devices VALUES ($hash, $account, now())';
    await pool.execute(
      "INSERT INTO accounts (email, role) VALUES ('bor@example.com', 'member')",
    );
    const other = "(SELECT id FROM accounts WHERE email = 'bor@example.com')";
    await refuses(insert(_bytes(1, 31)));
    await pool.execute(insert(_bytes(1)));
    await refuses(insert(_bytes(1)));
    await pool.execute(insert(_bytes(1), other));
    await pool.execute(insert(_bytes(2)));
    await pool.execute("DELETE FROM accounts WHERE email = 'ana@example.com'");
    expect(await count('known_devices'), 1);
  });

  test('one setup link at a time, and one invite per account', () async {
    String insert(int fill, String purpose, String account) =>
        'INSERT INTO one_time_tokens VALUES '
        "(${_bytes(fill)}, '$purpose', $account, now())";
    await refuses(insert(1, 'setup', _account));
    await refuses(insert(1, 'invite', 'NULL'));
    await refuses(insert(1, 'reset', 'NULL'));
    await pool.execute(insert(1, 'setup', 'NULL'));
    await refuses(insert(2, 'setup', 'NULL'));
    await pool.execute(insert(2, 'invite', _account));
    await refuses(insert(3, 'invite', _account));
    await pool.execute('DELETE FROM accounts');
    expect(await count('one_time_tokens'), 1);
  });

  test('the idle limit stays between 5 and 120 minutes', () async {
    await pool.execute('INSERT INTO auth_settings DEFAULT VALUES');
    await refuses('INSERT INTO auth_settings (only_row) VALUES (false)');
    await refuses('INSERT INTO auth_settings DEFAULT VALUES');
    await refuses('UPDATE auth_settings SET idle_minutes = 4');
    await refuses('UPDATE auth_settings SET idle_minutes = 121');
    final settings = await pool.execute(
      'SELECT idle_minutes FROM auth_settings',
    );
    expect(settings.single.single, 30);
  });
}
