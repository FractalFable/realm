import 'dart:io';

import 'package:realm_server_kit/realm_server_kit.dart';

/// The tables of this package, read from its `migrations` [folder].
///
/// Pass them to `migrate` before the app's own, which may refer to `accounts`.
MigrationSource authMigrations(Directory folder) =>
    MigrationSource.fromDirectory('realm_auth', folder);
