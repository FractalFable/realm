import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:realm_server_kit/realm_server_kit.dart';

import '../menu/repositories/postgres_menu_repository.dart';
import '../venue/repositories/postgres_venue_repository.dart';

/// Tavern's Postgres database, with every migration applied.
final class TavernDatabase._(final Pool<void> _pool) {
  /// Opens the database that `DATABASE_URL_FILE` or `DATABASE_URL` in
  /// [environment] names, and applies pending migrations. Returns `null` if
  /// neither is set.
  ///
  /// The migrations come from the folder `MIGRATIONS_DIR`, or
  /// [defaultMigrations].
  static Future<TavernDatabase?> open(
    Map<String, String> environment, {
    required Directory defaultMigrations,
  }) async {
    final url = readSecret(environment, 'DATABASE_URL');
    if (url == null) {
      return null;
    }
    final folder = switch (environment['MIGRATIONS_DIR']?.trim()) {
      null || '' => defaultMigrations,
      final path => Directory(path),
    };
    final migrations = MigrationSource.fromDirectory('tavern', folder);
    final pool = openDatabase(url);
    try {
      await migrate(pool, [migrations]);
    } on Object {
      await pool.close();
      rethrow;
    }
    return TavernDatabase._(pool);
  }

  /// The venue's menu.
  late final PostgresMenuRepository menu = PostgresMenuRepository(_pool);

  /// The venue's name, branding and opening hours.
  late final PostgresVenueRepository venue = PostgresVenueRepository(_pool);

  /// Closes all connections.
  Future<void> close() => _pool.close();
}
