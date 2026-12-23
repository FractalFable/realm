import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

/// Gives each test in the file a database of its own with the sign-in tables.
Pool<void> Function() useDatabase() {
  late TestPostgres postgres;
  late Pool<void> pool;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());
  setUp(() async {
    pool = await postgres.openEmptyDatabase();
    await migrate(pool, [authMigrations(Directory('migrations'))]);
  });
  tearDown(() => pool.close());
  return () => pool;
}

/// Hashes at once, so that tests do not wait. Counts how often it checked.
class FastHasher implements PasswordHasher {
  static const _form = r'$argon2id$test$';

  int checks = 0;

  /// Runs before each hash and check, for what happens in the meantime.
  Future<void> Function()? meanwhile;

  /// Makes [hash] fail, as when the server runs out of memory.
  bool isBroken = false;

  @override
  Future<String> hash(String password) async {
    await meanwhile?.call();
    return isBroken ? throw StateError('out of memory') : '$_form$password';
  }

  @override
  Future<bool> verify(String password, String? stored) async {
    checks++;
    await meanwhile?.call();
    return stored != null && stored.split(r'$').last == password;
  }

  @override
  bool needsRehash(String stored) => !stored.startsWith(_form);
}

/// Adds an account that signs in with [password], or has none yet.
Future<Account> addAccount(
  Pool<void> database, {
  String email = 'ana@example.com',
  String role = 'member',
  String? password = 'kava ob petih',
}) async {
  await database.execute(
    Sql.named(
      '''
INSERT INTO accounts (email, role, password_hash) VALUES (@email, @role, @hash)''',
    ),
    parameters: {
      'email': email,
      'role': role,
      'hash': password == null ? null : await FastHasher().hash(password),
    },
  );
  return (await AuthRepository(database).findByEmail(email))!;
}

/// Signs in the admin with [email], and confirms their password.
Future<CurrentSession> confirmedAdmin(AuthService auth, String email) async {
  final started = await auth.signIn(
    email: email,
    password: 'kava ob petih',
    client: '192.0.2.9',
  );
  final current = (await auth.resume(started.valueOrNull!.token))!;
  await auth.confirmPassword(current, 'kava ob petih');
  return current;
}
