import 'dart:convert';
import 'dart:io';

import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_protocol/grimoire_protocol.dart';
import 'package:grimoire_server/src/vaults/vault_repository.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_server.dart';

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  ApiErrorCode? code(ApiResult<Object?> result) => result.errorOrNull?.code;

  group('over time', () {
    late Pool<void> database;
    late VaultRepository vaults;
    late DateTime now;
    late String account;
    late String vault;

    Future<String> newAccount(String email) async =>
        (await database.execute(
              Sql.named(
                'INSERT INTO accounts (email, role) '
                "VALUES (@email, 'member') RETURNING id::text",
              ),
              parameters: {'email': email},
            )).single[0]!
            as String;

    setUp(() async {
      database = openDatabase(postgres.url(await postgres.createDatabase()));
      addTearDown(database.close);
      await migrate(database, [
        authMigrations(Directory('../../packages/realm_auth/migrations')),
        MigrationSource.fromDirectory('grimoire', Directory('migrations')),
      ]);
      now = DateTime.utc(2026, 12, 1, 9);
      vaults = VaultRepository(database, clock: () => now);
      account = await newAccount('ana@example.com');
      vault = (await vaults.saveKeys(account, keys())).valueOrNull!.vaultId;
    });

    Future<List<int>> revisions(String id) async => [
      for (final version in (await vaults.listVersions(account, id)).versions)
        version.revision,
    ];

    Future<void> save(String id, int revision, {int size = 400}) async {
      final note = blob(
        vault,
        id: id,
        revision: revision,
        fill: revision % 250 + 1,
        size: size,
      );
      expect((await vaults.save(account, note)).errorOrNull, isNull);
    }

    /// How many versions the table has, whoever may see them.
    Future<int> stored() async =>
        (await database.execute('SELECT count(*) FROM vault_blob_versions'))
                .single[0]!
            as int;

    test('keeps one version every ten minutes, and what was there before a '
        'break', () async {
      final id = newBlobId();
      await save(id, 0);
      expect(await revisions(id), isEmpty);
      for (var revision = 1; revision <= 25; revision++) {
        now = now.add(const Duration(minutes: 1));
        await save(id, revision);
      }
      expect(await revisions(id), [20, 10, 0]);

      // Somebody opens the note after a month, and types over it.
      now = now.add(const Duration(days: 30));
      await save(id, 26);
      expect((await revisions(id)).first, 25);
      final old = await vaults.findVersion(
        account,
        VersionRequest(blobId: id, revision: 25),
      );
      expect(old.valueOrNull!.revision, 25);
      expect(old.valueOrNull!.nonceBase64, bytes(24, 26));
      expect(old.valueOrNull!.ciphertextBase64, bytes(400, 26));
      expect(
        (await vaults.listVersions(account, id)).versions.first.updatedAt,
        DateTime.utc(2026, 12, 1, 9, 25),
        reason: 'when it was written, not when it was replaced',
      );
    });

    test('keeps a text that is suddenly much shorter', () async {
      final id = newBlobId();
      await save(id, 0);
      now = now.add(const Duration(minutes: 1));
      await save(id, 1);
      now = now.add(const Duration(minutes: 1));
      await save(id, 2, size: 300);
      expect(await revisions(id), [0]);
      now = now.add(const Duration(minutes: 1));
      await save(id, 3, size: 100);
      expect(await revisions(id), [2, 0]);
    });

    test('after a day, only the last version of each day stays', () async {
      final id = newBlobId();
      var revision = 0;
      for (var day = 0; day < 3; day++) {
        for (var hour = 0; hour < 3; hour++) {
          await save(id, revision++);
          now = now.add(const Duration(hours: 1));
        }
        now = now.add(const Duration(hours: 21));
      }
      // Of the last day all, except for what the note has now.
      expect(await revisions(id), [7, 6, 5, 2]);
    });

    test('keeps only so many versions, and so many bytes', () async {
      final id = newBlobId();
      for (var revision = 0; revision <= maxVersionsPerBlob + 5; revision++) {
        await save(id, revision);
        now = now.add(const Duration(days: 1));
      }
      final kept = await revisions(id);
      expect(kept, hasLength(maxVersionsPerBlob));
      expect(kept.first, maxVersionsPerBlob + 4);

      final large = newBlobId();
      for (var revision = 0; revision < 24; revision++) {
        await save(large, revision, size: maxBlobBytes);
        now = now.add(const Duration(days: 1));
      }
      expect(await revisions(large), hasLength(20));
    });

    test('keeps the revision of now when asked, once', () async {
      final id = newBlobId();
      await save(id, 0);
      await save(id, 1);
      await save(id, 2);
      final request = VersionRequest(blobId: id, revision: 2);
      for (var i = 0; i < 2; i++) {
        expect((await vaults.keepVersion(account, request)).isOk, isTrue);
      }
      expect(await revisions(id), [0], reason: 'the note still has 2');
      await save(id, 3);
      expect(await revisions(id), [2, 0]);
      expect(
        code(await vaults.keepVersion(account, request)),
        ApiErrorCode.conflict,
      );
    });

    test('nothing is left after a delete', () async {
      final id = newBlobId();
      await save(id, 0);
      await save(id, 1);
      expect(await stored(), 1);
      await vaults.delete(account, DeleteBlobRequest(blobId: id, revision: 1));
      expect(await stored(), 0);
      expect(await revisions(id), isEmpty);
      expect(
        code(
          await vaults.keepVersion(
            account,
            VersionRequest(blobId: id, revision: 1),
          ),
        ),
        ApiErrorCode.notFound,
      );
    });

    for (final (name, sql) in [
      ('note', 'UPDATE vault_blobs SET nonce = NULL, ciphertext = NULL'),
      ('vault', 'DELETE FROM vault_blobs'),
    ]) {
      test('no version is stored while its $name is being deleted', () async {
        final id = newBlobId();
        await save(id, 0);
        late final Future<List<ApiResult<Object?>>> meanwhile;
        await database.runTx((tx) async {
          await tx.execute(sql);
          meanwhile = Future.wait([
            vaults.keepVersion(
              account,
              VersionRequest(blobId: id, revision: 0),
            ),
            vaults.save(account, blob(vault, id: id, revision: 1, fill: 9)),
          ]);
          // Both have reached the database by now, and wait for this to end.
          await Future<void>.delayed(const Duration(milliseconds: 500));
        });
        expect(
          (await meanwhile).map(code),
          everyElement(ApiErrorCode.notFound),
        );
        expect(await stored(), 0);
      });
    }

    test('a vault with versions can be deleted', () async {
      final id = newBlobId();
      await save(id, 0);
      await save(id, 1);
      expect(await stored(), 1);
      expect(await vaults.deleteVault('ana@example.com'), 1);
      expect(await stored(), 0);
    });

    test('a save that comes twice, or too late, keeps no version of '
        'its own', () async {
      final id = newBlobId();
      await save(id, 0);
      await save(id, 1);
      await save(id, 1);
      expect(await revisions(id), [0]);
      final late = blob(vault, id: id, revision: 1, fill: 77);
      expect(code(await vaults.save(account, late)), ApiErrorCode.conflict);
      expect(await stored(), 1);
    });
  });

  test('the new table comes to a server that has notes already', () async {
    final folder = Directory.systemTemp.createTempSync('migrations');
    addTearDown(() => folder.deleteSync(recursive: true));
    File('migrations/0001_vaults.sql')
        .copySync('${folder.path}/0001_vaults.sql');
    final database = openDatabase(
      postgres.url(await postgres.createDatabase()),
    );
    addTearDown(database.close);
    List<MigrationSource> sources(Directory own) => [
      authMigrations(Directory('../../packages/realm_auth/migrations')),
      MigrationSource.fromDirectory('grimoire', own),
    ];
    await migrate(database, sources(folder));
    final vault = newBlobId();
    final note = newBlobId();
    await database.execute('''
WITH account AS (
  INSERT INTO accounts (email, role) VALUES ('ana@example.com', 'member')
  RETURNING id
), vault AS (
  INSERT INTO vaults (account_id, vault_id, revision, key_version, cipher_suite,
    memory_kib, iterations, parallelism, salt, passphrase_nonce,
    passphrase_box, recovery_nonce, recovery_box)
  SELECT id, '$vault', 0, 1, 'xchacha20Poly1305', 19456, 2, 1,
    decode(repeat('07', 16), 'hex'), decode(repeat('01', 24), 'hex'),
    decode(repeat('01', 48), 'hex'), decode(repeat('01', 24), 'hex'),
    decode(repeat('01', 48), 'hex')
  FROM account
)
SELECT 1''');
    await database.execute('''
INSERT INTO vault_blobs (vault_id, blob_id, revision, key_version, cipher_suite,
  nonce, ciphertext, updated_at)
VALUES ('$vault', '$note', 4, 1, 'xchacha20Poly1305',
  decode(repeat('05', 24), 'hex'), decode(repeat('05', 40), 'hex'),
  '2026-11-01T09:00:00Z')''');
    await migrate(database, sources(Directory('migrations')));

    final account =
        (await database.execute('SELECT id::text FROM accounts')).single[0]!
            as String;
    final vaults = VaultRepository(database);
    final next = blob(vault, id: note, revision: 5, fill: 6);
    expect((await vaults.save(account, next)).isOk, isTrue);
    final versions = await vaults.listVersions(account, note);
    expect(versions.versions.single.revision, 4);
    expect(versions.versions.single.updatedAt, DateTime.utc(2026, 11, 1, 9));
  });

  test('only its own person reaches a version', () async {
    final server = await startServer(postgres);
    final ana = await signUp(server, 'ana@example.com');
    final bor = await signUp(server, 'bor@example.com');
    final vault = (await ana.call(saveVaultKeys, keys())).valueOrNull!.vaultId;
    await bor.call(saveVaultKeys, keys());
    final first = blob(vault);
    await ana.call(saveBlob, first);
    final id = first.blobId;
    await ana.call(saveBlob, blob(vault, id: id, revision: 1, fill: 2));

    final list = ListVersionsRequest(blobId: id);
    final old = VersionRequest(blobId: id, revision: 0);
    final now = VersionRequest(blobId: id, revision: 1);
    final found = (await ana.call(listVersions, list)).valueOrNull!.versions;
    expect(found.single.revision, 0);
    expect(
      (await ana.call(getVersion, old)).valueOrNull!.ciphertextBase64,
      first.ciphertextBase64,
    );
    expect((await ana.call(keepVersion, now)).isOk, isTrue);

    expect((await bor.call(listVersions, list)).valueOrNull!.versions, isEmpty);
    for (final result in [
      await bor.call(getVersion, old),
      await bor.call(keepVersion, now),
    ]) {
      expect(code(result), ApiErrorCode.notFound);
    }
    final stranger = server.open();
    for (final result in [
      await stranger.call(listVersions, list),
      await stranger.call(getVersion, old),
      await stranger.call(keepVersion, now),
    ]) {
      expect(code(result), ApiErrorCode.unauthorized);
    }
    expect(
      code(await ana.call(keepVersion, now, site: 'cross-site')),
      ApiErrorCode.forbidden,
    );
    expect(
      code(await ana.send(getVersion, jsonEncode({'blobId': 'title'}))),
      ApiErrorCode.badRequest,
    );
  });
}
