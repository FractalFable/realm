import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:tavern_protocol/tavern_protocol.dart' show ordersChangedEvent;

import '../menu/repositories/menu_edit_repository.dart';
import '../menu/repositories/postgres_menu_repository.dart';
import '../menu/services/menu_edit_service.dart';
import '../orders/repositories/order_repository.dart';
import '../orders/services/order_service.dart';
import '../shifts/repositories/shift_repository.dart';
import '../shifts/services/shift_service.dart';
import '../staff/repositories/staff_repository.dart';
import '../staff/services/staff_service.dart';
import '../tables/repositories/table_repository.dart';
import '../tables/services/table_service.dart';
import '../venue/repositories/postgres_venue_repository.dart';

/// Tavern's Postgres database, with every migration applied.
final class TavernDatabase._(final Pool<void> _pool) {
  /// Opens the database that `DATABASE_URL_FILE` or `DATABASE_URL` in
  /// [environment] names, and applies pending migrations. Returns `null` if
  /// neither is set.
  ///
  /// Tavern's migrations come from the folder `MIGRATIONS_DIR`, or
  /// [defaultMigrations]. Those of `realm_auth`, which run first, come from
  /// `AUTH_MIGRATIONS_DIR`, or [defaultAuthMigrations].
  static Future<TavernDatabase?> open(
    Map<String, String> environment, {
    required Directory defaultMigrations,
    required Directory defaultAuthMigrations,
  }) async {
    final url = readSecret(environment, 'DATABASE_URL');
    if (url == null) {
      return null;
    }
    Directory folder(String name, Directory fallback) =>
        switch (environment[name]?.trim()) {
          null || '' => fallback,
          final path => Directory(path),
        };
    final migrations = [
      authMigrations(folder('AUTH_MIGRATIONS_DIR', defaultAuthMigrations)),
      MigrationSource.fromDirectory(
        'tavern',
        folder('MIGRATIONS_DIR', defaultMigrations),
      ),
    ];
    final pool = openDatabase(url);
    try {
      await migrate(pool, migrations);
    } on Object {
      await pool.close();
      rethrow;
    }
    return TavernDatabase._(pool);
  }

  /// The venue's menu.
  late final PostgresMenuRepository menu = PostgresMenuRepository(_pool);

  /// Changes the menu.
  late final MenuEditService menuEditing = MenuEditService(
    MenuEditRepository(_pool),
  );

  /// The venue's name, branding and opening hours.
  late final PostgresVenueRepository venue = PostgresVenueRepository(_pool);

  /// Signs staff in and out.
  late final AuthService auth = AuthService(
    AuthRepository(_pool),
    OneTimeTokenRepository(_pool),
  );

  /// The people who work at the venue.
  late final StaffService staff = StaffService(
    auth,
    AccountService(_pool),
    StaffRepository(_pool),
  );

  /// The venue's tables.
  late final TableService tables = TableService(TableRepository(_pool));

  /// What guests order.
  late final OrderService orders = OrderService(
    OrderRepository(_pool),
    onChanged: () => live.publish(ordersChangedEvent),
  );

  /// Who works when.
  late final ShiftService shifts = ShiftService(ShiftRepository(_pool));

  /// Tells the staff's screens about changes.
  final LiveHub live = LiveHub();

  /// Closes all connections.
  Future<void> close() => _pool.close();
}
