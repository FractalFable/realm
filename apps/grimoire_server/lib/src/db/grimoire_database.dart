import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_server_kit/realm_server_kit.dart';

import '../vaults/vault_repository.dart';

/// Grimoire's Postgres database, and what works with it.
final class GrimoireDatabase._(
  final Pool<void> _pool, {
  required final PasswordHasher _hasher,
  required final DateTime Function() _clock,
}) {
  /// Opens the database at [url] and brings its tables up to date.
  static Future<GrimoireDatabase> open(
    String url, {
    required Directory migrations,
    required Directory authMigrationsFolder,
    PasswordHasher hasher = const PasswordHasher(),
    DateTime Function() clock = DateTime.now,
  }) async {
    final sources = [
      authMigrations(authMigrationsFolder),
      MigrationSource.fromDirectory('grimoire', migrations),
    ];
    final pool = openDatabase(url);
    try {
      await migrate(pool, sources);
    } on Object {
      await pool.close();
      rethrow;
    }
    return GrimoireDatabase._(pool, hasher: hasher, clock: clock);
  }

  /// Signs people in and out.
  late final AuthService auth = AuthService(
    AuthRepository(_pool),
    OneTimeTokenRepository(_pool),
    hasher: _hasher,
    clock: _clock,
  );

  /// Creates accounts for others.
  late final AccountService accounts = AccountService(_pool, clock: _clock);

  /// Everybody's encrypted notes.
  late final VaultRepository vaults = VaultRepository(_pool, clock: _clock);

  /// Closes all connections.
  Future<void> close() => _pool.close();
}
