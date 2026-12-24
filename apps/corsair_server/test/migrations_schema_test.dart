import 'dart:io';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_server/corsair_server.dart';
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

  test('CorsairServerConfig parses defaults and validates values', () {
    final defaults = CorsairServerConfig.fromEnvironment(const {});
    expect(defaults.registrationMode, RegistrationMode.open);
    expect(defaults.resourceLabel, 'Energy');
    expect(defaults.cardPackUrl, isNull);
    expect(defaults.trustProxy, isFalse);
    expect(defaults.port, 8080);
    expect(defaults.host, '127.0.0.1');

    final custom = CorsairServerConfig.fromEnvironment(const {
      'CORSAIR_REGISTRATION_MODE': 'inviteOnly',
      'CORSAIR_RESOURCE_LABEL': 'Power',
      'CORSAIR_CARD_PACK_URL': 'https://example.com/pack.json',
      'PUBLIC_URL': 'https://example.com',
      'TRUST_PROXY': 'true',
      'PORT': '9090',
      'HOST': '0.0.0.0',
    });
    expect(custom.registrationMode, RegistrationMode.inviteOnly);
    expect(custom.resourceLabel, 'Power');
    expect(custom.cardPackUrl, 'https://example.com/pack.json');
    expect(custom.publicUrl, Uri.parse('https://example.com'));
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
