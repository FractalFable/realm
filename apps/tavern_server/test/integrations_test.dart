import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart' show Pool;
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'open_venue.dart';

const _none = EmptyPayload();
const _key = 'example-key-0123456789';

String _masterKey(int first) => base64.encode([first, ...List.filled(31, 7)]);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  Future<OpenVenue> open([
    Map<String, String>? environment,
    bool isCopy = true,
  ]) => openVenue(
    postgres,
    isCopy: isCopy,
    environment: environment ?? {'REALM_MASTER_KEY': _masterKey(1)},
  );
  Pool<void> connect(OpenVenue venue) {
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    return pool;
  }

  /// The same database after a restart with another master key.
  Future<IntegrationService> restart(
    OpenVenue venue,
    String? masterKey, {
    String? fixedKey,
  }) async {
    final database = (await TavernDatabase.open(
      {
        'DATABASE_URL': venue.databaseUrl,
        'REALM_MASTER_KEY': ?masterKey,
        'PAYMENTS_API_KEY': ?fixedKey,
      },
      defaultMigrations: Directory('migrations'),
      defaultAuthMigrations: Directory('../../packages/realm_auth/migrations'),
    ))!;
    addTearDown(database.close);
    return database.integrations;
  }

  Future<ApiResult<void>> save(
    Browser who, {
    IntegrationProvider provider = .payments,
    String key = _key,
  }) => who.call(
    saveIntegrationKey,
    SaveIntegrationKeyRequest(provider: provider, key: key),
  );
  Future<ApiResult<void>> delete(Browser who) =>
      who.call(deleteIntegrationKey, const IntegrationRequest(.payments));
  Future<IntegrationListDto> list(OpenVenue venue) async =>
      (await venue.boss.call(getIntegrations, _none)).valueOrNull!;
  IntegrationDto payments(IntegrationListDto list) => list.integrations
      .singleWhere((entry) => entry.status.provider == .payments);
  void expectCode(ApiResult<Object?> result, ApiErrorCode code) =>
      expect(result.errorOrNull?.code, code);

  test('an admin saves, replaces and deletes a key', () async {
    final venue = await open();
    final empty = await list(venue);
    expect(empty.canSave, isTrue);
    expect(
      empty.integrations.map((entry) => entry.status),
      IntegrationProvider.values.map((p) => IntegrationKeyStatus(provider: p)),
    );
    expect(await venue.database.integrations.keyFor(.payments), isNull);

    expect((await save(venue.boss, key: ' $_key\n')).isOk, isTrue);
    final saved = payments(await list(venue));
    expect(saved.status.source, KeySource.encryptedVault);
    expect(saved.status.keyHint, '...6789');
    expect(saved.status.updatedAt, isNotNull);
    expect(saved.isUnreadable, isFalse);
    expect(await venue.database.integrations.keyFor(.payments), _key);
    expect(await venue.database.integrations.keyFor(.email), isNull);

    expect((await save(venue.boss, key: 'short')).isOk, isTrue);
    expect(payments(await list(venue)).status.keyHint, isNull);
    expect(await venue.database.integrations.keyFor(.payments), 'short');

    expect((await delete(venue.boss)).isOk, isTrue);
    expect(payments(await list(venue)).status.isConfigured, isFalse);
    expect(await venue.database.integrations.keyFor(.payments), isNull);
    expectCode(await delete(venue.boss), .notFound);

    final changes = await connect(venue).execute('''
SELECT c.provider, c.change, a.email FROM integration_credential_changes c
JOIN accounts a ON a.id = c.account_id ORDER BY c.id''');
    expect(changes, [
      ['payments', 'saved', 'boss@example.com'],
      ['payments', 'saved', 'boss@example.com'],
      ['payments', 'deleted', 'boss@example.com'],
    ]);
  });

  test('only an admin who confirmed their password gets in', () async {
    final venue = await open();
    await save(venue.boss);
    for (final (who, code) in [
      (venue.guest, ApiErrorCode.unauthorized),
      (venue.waiter, ApiErrorCode.forbidden),
    ]) {
      expectCode(await who.call(getIntegrations, _none), code);
      expectCode(await save(who, key: 'other'), code);
      expectCode(await delete(who), code);
    }
    // Signed in, but without confirming.
    await connect(venue).execute(
      'UPDATE sessions SET elevated_at = NULL, elevated_last_used_at = NULL',
    );
    expectCode(await venue.boss.call(getIntegrations, _none), .forbidden);
    expectCode(await save(venue.boss, key: 'other'), .forbidden);
    expectCode(await delete(venue.boss), .forbidden);
    expect(await venue.database.integrations.keyFor(.payments), _key);
  });

  test('the database never holds the key itself', () async {
    final venue = await open();
    await save(venue.boss);
    final rows = await connect(venue).execute('''
SELECT c::text, encode(wrapped_key, 'escape'), encode(ciphertext, 'escape')
FROM integration_credentials c''');
    expect('$rows', contains('6789'));
    expect('$rows', isNot(contains('example-key')));
    expect('$rows', isNot(contains(utf8.encode(_key).map(_hex).join())));
  });

  test('refuses what cannot be a key', () async {
    final venue = await open();
    for (final key in ['', '  ', 'two words', 'ključ', 'x' * 4097]) {
      final result = await save(venue.boss, key: key);
      expectCode(result, .validationFailed);
      expect(result.errorOrNull!.fieldErrors, {'key': 'invalid'});
    }
    expect((await save(venue.boss, key: 'x' * 4096)).isOk, isTrue);
    expect(await venue.database.integrations.keyFor(.payments), 'x' * 4096);
  });

  test('hints only at the last part of a key', () async {
    final venue = await open();
    for (final (last, hint) in [
      ('b7Qx', null),
      ('0123456789abcde', null),
      ('0123456789abcd==', '...cd=='),
    ]) {
      final key = ServiceKey('example', ['42', 'x' * 20, last]).encode();
      expect((await save(venue.boss, key: key)).isOk, isTrue);
      expect(payments(await list(venue)).status.keyHint, hint);
    }
  });

  test('a key in the server settings wins, and cannot be changed', () async {
    final venue = await open({
      'REALM_MASTER_KEY': _masterKey(1),
      'PAYMENTS_API_KEY': 'from-the-settings-1234',
    });
    final status = payments(await list(venue)).status;
    expect(status.source, KeySource.environment);
    expect(status.keyHint, '...1234');
    for (final result in [await save(venue.boss), await delete(venue.boss)]) {
      expectCode(result, .conflict);
      expect(result.errorOrNull!.fieldErrors, {'provider': 'fixed'});
    }
    expect(
      await venue.database.integrations.keyFor(.payments),
      'from-the-settings-1234',
    );
    expect((await save(venue.boss, provider: .email)).isOk, isTrue);
  });

  test('without a master key, nothing is saved', () async {
    final venue = await open(const {});
    expect((await list(venue)).canSave, isFalse);
    final result = await save(venue.boss);
    expectCode(result, .conflict);
    expect(result.errorOrNull!.fieldErrors, {'masterKey': 'missing'});
    expect(await venue.database.integrations.useNewestMasterKey(), isEmpty);
  });

  test('moves to a new master key', () async {
    final venue = await open();
    await save(venue.boss);
    final before = payments(await list(venue));
    final both = await restart(venue, '2:${_masterKey(2)},1:${_masterKey(1)}');
    expect(await both.keyFor(.payments), _key);
    expect(await both.useNewestMasterKey(), isEmpty);
    expect(payments(await both.list()), before);

    final onlyNew = await restart(venue, '2:${_masterKey(2)}');
    expect(await onlyNew.keyFor(.payments), _key);
    expect(await onlyNew.useNewestMasterKey(), isEmpty);
  });

  test('says which keys no longer open, and they can be replaced', () async {
    final venue = await open();
    await save(venue.boss);
    for (final masterKey in [null, _masterKey(9), '2:${_masterKey(2)}']) {
      final service = await restart(venue, masterKey);
      expect(await service.useNewestMasterKey(), [
        IntegrationProvider.payments,
      ]);
      expect(payments(await service.list()).isUnreadable, isTrue);
      expect(await service.keyFor(.payments), isNull);
    }
    // Nobody has to act if the settings have a key.
    final fixed = await restart(venue, null, fixedKey: 'from-the-settings');
    expect(await fixed.useNewestMasterKey(), isEmpty);
    // Nothing was lost by trying.
    expect(await venue.database.integrations.keyFor(.payments), _key);

    final boss = await connect(
      venue,
    ).execute("SELECT id::text FROM accounts WHERE email = 'boss@example.com'");
    final service = await restart(venue, _masterKey(9));
    await service.save(
      const SaveIntegrationKeyRequest(provider: .payments, key: 'new-key'),
      accountId: boss.single.single! as String,
    );
    expect(await service.keyFor(.payments), 'new-key');
  });

  test('a key moved to another provider or venue does not open', () async {
    // Their ids must differ by what the migrations do.
    final venue = await open(null, false);
    final other = await open(null, false);
    await save(venue.boss);
    final pool = connect(venue);
    await pool.execute("UPDATE integration_credentials SET provider = 'email'");
    expect(await venue.database.integrations.keyFor(.email), isNull);
    await pool.execute(
      "UPDATE integration_credentials SET provider = 'payments'",
    );
    expect(await venue.database.integrations.keyFor(.payments), _key);

    final ids = [
      for (final each in [venue, other])
        (await connect(each)
                .execute('SELECT venue_id::text FROM integration_vault'))
            .single
            .single,
    ];
    expect(ids.first, isNot(ids.last));
    await pool.execute("UPDATE integration_vault SET venue_id = '${ids.last}'");
    final moved = await restart(venue, _masterKey(1));
    expect(await moved.keyFor(.payments), isNull);
  });

  test('bad settings stop the server without showing the value', () {
    for (final (name, value) in [
      ('REALM_MASTER_KEY', 'correct-horse'),
      ('SMS_API_KEY', 'correct horse'),
    ]) {
      expect(
        () => IntegrationSettings.fromEnvironment({name: value}),
        throwsA(
          isA<StateError>()
              .having((e) => e.message, 'message', contains(name))
              .having((e) => e.message, 'message', isNot(contains('horse'))),
        ),
      );
    }
  });

  test('the database refuses bad rows', () async {
    final pool = connect(await open());
    const wrapped = "decode(repeat('00', 72), 'hex')";
    const text = "decode(repeat('00', 41), 'hex')";
    for (final values in [
      "('fax', 1, $wrapped, $text, NULL)",
      "('sms', 0, $wrapped, $text, NULL)",
      "('sms', 1, '', $text, NULL)",
      "('sms', 1, $wrapped, '', NULL)",
      "('sms', 1, $wrapped, $text, 'whole-key')",
    ]) {
      await expectLater(
        pool.execute(
          'INSERT INTO integration_credentials (provider, master_key_version, '
          'wrapped_key, ciphertext, key_hint) VALUES $values',
        ),
        throwsA(anything),
        reason: values,
      );
    }
    await expectLater(
      pool.execute('INSERT INTO integration_vault DEFAULT VALUES'),
      throwsA(anything),
    );
  });
}

String _hex(int byte) => byte.toRadixString(16).padLeft(2, '0');
