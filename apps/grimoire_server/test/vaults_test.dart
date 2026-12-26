import 'dart:convert';
import 'dart:io';

import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_protocol/grimoire_protocol.dart';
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

  late TestServer server;
  late TestBrowser ana;
  setUp(() async {
    server = await startServer(postgres);
    ana = await signUp(server, 'ana@example.com');
  });

  Future<String> openVault(TestBrowser browser) async {
    final result = await browser.call(saveVaultKeys, keys());
    return result.valueOrNull!.vaultId;
  }

  Future<List<EncryptedBlobEnvelope>> list(TestBrowser browser) async {
    final all = <EncryptedBlobEnvelope>[];
    while (true) {
      final page = await browser.call(
        listBlobs,
        ListBlobsRequest(after: all.lastOrNull?.blobId),
      );
      if (page.valueOrNull!.blobs.isEmpty) {
        return all;
      }
      all.addAll(page.valueOrNull!.blobs);
    }
  }

  ApiErrorCode? code(ApiResult<Object?> result) => result.errorOrNull?.code;

  test('all migrations together match schema.sql', () async {
    final names = [
      await postgres.createDatabase(),
      await postgres.createDatabase(),
    ];
    final [migrated, written] = [
      for (final name in names) openDatabase(postgres.url(name)),
    ];
    await migrate(migrated, [
      authMigrations(Directory('../../packages/realm_auth/migrations')),
      MigrationSource.fromDirectory('grimoire', Directory('migrations')),
    ]);
    await written.executeAll(File('schema.sql').readAsStringSync());
    await migrated.close();
    await written.close();
    expect(
      await postgres.dumpSchema(names.last),
      await postgres.dumpSchema(names.first),
      reason: 'Update schema.sql together with the migrations.',
    );
  });

  test('a vault is set up once, and keeps its keys', () async {
    expect(
      (await ana.call(getVault, const EmptyPayload())).valueOrNull,
      const VaultStatusDto(null),
    );
    final first = keys();
    expect((await ana.call(saveVaultKeys, first)).valueOrNull, first);
    // The answer got lost, so the app sends it again.
    expect((await ana.call(saveVaultKeys, first)).valueOrNull, first);
    // Another tab sets up a vault too: it would make the first notes unreadable.
    expect(code(await ana.call(saveVaultKeys, keys())), ApiErrorCode.conflict);
    expect(
      (await ana.call(getVault, const EmptyPayload())).valueOrNull,
      VaultStatusDto(first),
    );
  });

  test('a new passphrase replaces the keys only if nobody else did', () async {
    final id = await openVault(ana);
    final next = keys(vaultId: id, revision: 1, fill: 2);
    expect((await ana.call(saveVaultKeys, next)).valueOrNull, next);
    for (final refused in [
      keys(vaultId: id, revision: 1, fill: 3),
      keys(vaultId: id, revision: 3, fill: 3),
      keys(revision: 2, fill: 3),
    ]) {
      expect(
        code(await ana.call(saveVaultKeys, refused)),
        ApiErrorCode.conflict,
      );
    }
    expect(
      (await ana.call(getVault, const EmptyPayload())).valueOrNull?.keys,
      next,
    );
  });

  test('a note is kept, changed, and deleted', () async {
    final vault = await openVault(ana);
    final first = blob(vault);
    final saved = (await ana.call(saveBlob, first)).valueOrNull!;
    expect(saved.ciphertextBase64, first.ciphertextBase64);
    expect(saved.updatedAt.isAfter(first.updatedAt), isTrue);

    final second = blob(vault, id: first.blobId, revision: 1, fill: 2);
    expect((await ana.call(saveBlob, second)).isOk, isTrue);
    final kept = (await list(ana)).single;
    expect(kept.revision, 1);
    expect(kept.nonceBase64, second.nonceBase64);
    expect(kept.ciphertextBase64, second.ciphertextBase64);

    DeleteBlobRequest delete(int revision) =>
        DeleteBlobRequest(blobId: first.blobId, revision: revision);
    expect(
      code(await ana.call(deleteBlob, delete(0))),
      ApiErrorCode.conflict,
      reason: 'they saw an older text',
    );
    expect(await list(ana), hasLength(1));
    expect((await ana.call(deleteBlob, delete(1))).isOk, isTrue);
    expect((await ana.call(deleteBlob, delete(1))).isOk, isTrue);
    expect(await list(ana), isEmpty);
    expect(
      code(
        await ana.call(saveBlob, blob(vault, id: first.blobId, revision: 2)),
      ),
      ApiErrorCode.notFound,
    );
    // The very first save, whose answer got lost, arrives once more.
    expect(code(await ana.call(saveBlob, first)), ApiErrorCode.notFound);
    expect(await list(ana), isEmpty);
  });

  test('deleting a note twice at the same moment is fine', () async {
    final vault = await openVault(ana);
    for (var i = 0; i < 10; i++) {
      final note = blob(vault);
      await ana.call(saveBlob, note);
      final deletion = DeleteBlobRequest(blobId: note.blobId, revision: 0);
      final results = await Future.wait([
        for (var n = 0; n < 4; n++) ana.call(deleteBlob, deletion),
      ]);
      expect(results.map(code), everyElement(isNull));
    }
    expect(await list(ana), isEmpty);
  });

  test('of two devices that change a note, the second is told', () async {
    final vault = await openVault(ana);
    final first = blob(vault);
    await ana.call(saveBlob, first);
    final results = await Future.wait([
      for (final fill in [2, 3, 4])
        ana.call(
          saveBlob,
          blob(vault, id: first.blobId, revision: 1, fill: fill),
        ),
    ]);
    expect(results.where((r) => r.isOk), hasLength(1));
    expect(results.map(code).nonNulls, everyElement(ApiErrorCode.conflict));
    // Whoever won and did not hear it sends the same again.
    final won = results.indexWhere((r) => r.isOk) + 2;
    final again = blob(vault, id: first.blobId, revision: 1, fill: won);
    expect((await ana.call(saveBlob, again)).isOk, isTrue);
    expect(
      code(await ana.call(saveBlob, blob(vault, id: first.blobId, fill: 5))),
      ApiErrorCode.conflict,
      reason: 'a new note never replaces an old one',
    );
    expect((await list(ana)).single.nonceBase64, again.nonceBase64);
  });

  test('nobody reaches the vault of somebody else', () async {
    final anasVault = await openVault(ana);
    final secret = blob(anasVault);
    await ana.call(saveBlob, secret);
    final bor = await signUp(server, 'bor@example.com');

    Future<void> tryAll() async {
      expect(await list(bor), isEmpty);
      for (final attempt in [
        blob(anasVault),
        blob(anasVault, id: secret.blobId, revision: 1, fill: 5),
      ]) {
        expect(code(await bor.call(saveBlob, attempt)), ApiErrorCode.forbidden);
      }
      // As if it had never been there.
      final gone = DeleteBlobRequest(blobId: secret.blobId, revision: 0);
      expect((await bor.call(deleteBlob, gone)).isOk, isTrue);
      expect((await list(ana)).single.nonceBase64, secret.nonceBase64);
    }

    await tryAll();
    expect(
      code(await bor.call(saveVaultKeys, keys(vaultId: anasVault))),
      ApiErrorCode.conflict,
    );
    final borsVault = await openVault(bor);
    await tryAll();
    // The same id in another vault is another note.
    final same = blob(borsVault, id: secret.blobId, fill: 6);
    expect((await bor.call(saveBlob, same)).isOk, isTrue);
    expect((await list(bor)).single.vaultId, borsVault);
    expect((await list(ana)).single.vaultId, anasVault);
  });

  test('without a sign-in, or from another site, nothing opens', () async {
    final vault = await openVault(ana);
    final stranger = server.open();
    final deletion = DeleteBlobRequest(blobId: newBlobId(), revision: 0);
    for (final result in [
      await stranger.call(getVault, const EmptyPayload()),
      await stranger.call(saveVaultKeys, keys()),
      await stranger.call(listBlobs, const ListBlobsRequest()),
      await stranger.call(saveBlob, blob(vault)),
      await stranger.call(deleteBlob, deletion),
    ]) {
      expect(code(result), ApiErrorCode.unauthorized);
    }
    for (final result in [
      await ana.call(saveVaultKeys, keys(), site: 'same-site'),
      await ana.call(saveBlob, blob(vault), site: 'cross-site'),
      await ana.call(deleteBlob, deletion, site: 'cross-site'),
    ]) {
      expect(code(result), ApiErrorCode.forbidden);
    }
    expect(await list(ana), isEmpty);
  });

  test('large vaults come in pages, and the largest note fits', () async {
    final vault = await openVault(ana);
    final sizes = [maxBlobBytes, 600000, 600000, 100, 100];
    for (final size in sizes) {
      final saved = await ana.call(saveBlob, blob(vault, size: size));
      expect(saved.errorOrNull, isNull);
    }
    final first = await ana.call(listBlobs, const ListBlobsRequest());
    expect(first.valueOrNull!.blobs.length, lessThan(sizes.length));
    final all = await list(ana);
    expect(all.map((b) => b.blobId).toSet(), hasLength(sizes.length));
    expect(
      [for (final b in all) base64Decode(b.ciphertextBase64).length]..sort(),
      sizes..sort(),
    );
  });

  test('refuses ids and sizes that no device sends', () async {
    final vault = await openVault(ana);
    final good = blob(vault).toJson();
    for (final bad in <String, Object?>{
      'blobId': 'my-secret-title',
      'vaultId': vault.toUpperCase(),
      'revision': -1,
      'keyVersion': 0,
      'cipherSuite': 'none',
      'nonceBase64': bytes(12),
      'ciphertextBase64': bytes(maxBlobBytes + 1),
    }.entries) {
      final result = await ana.send(
        saveBlob,
        jsonEncode({...good, bad.key: bad.value}),
      );
      expect(code(result), ApiErrorCode.badRequest, reason: bad.key);
    }
    expect(await list(ana), isEmpty);
  });

  test('the host makes accounts and new passwords, but never opens '
      'notes', () async {
    final bor = await signUp(server, 'bor@example.com');
    final vault = await openVault(bor);
    await bor.call(saveBlob, blob(vault));
    final accounts = server.database.accounts;
    expect(
      code(await accounts.createFromHost(' BOR@example.com ')),
      ApiErrorCode.conflict,
    );
    expect(
      code(await accounts.inviteAgainFromHost('nobody@example.com')),
      ApiErrorCode.notFound,
    );
    expect(
      code(await accounts.inviteAgainFromHost('ana@example.com')),
      ApiErrorCode.notFound,
      reason: 'an admin needs reset-admin',
    );
    expect((await ana.call(getSession, const EmptyPayload())).isOk, isTrue);

    final invite = await accounts.inviteAgainFromHost('bor@example.com');
    expect(
      code(await bor.call(getSession, const EmptyPayload())),
      ApiErrorCode.unauthorized,
    );
    final back = server.open();
    await back.call(
      acceptInvite,
      AcceptInviteRequest(
        token: invite.valueOrNull!.token,
        password: 'another-lantern-compass-43',
      ),
    );
    expect(await list(back), hasLength(1), reason: 'the notes stay');
  });

  test('deleting a vault lets only that person start again', () async {
    final bor = await signUp(server, 'bor@example.com');
    for (final browser in [ana, bor]) {
      await browser.call(saveBlob, blob(await openVault(browser)));
    }
    final vaults = server.database.vaults;
    expect(await vaults.deleteVault('nobody@example.com'), isNull);
    expect(await vaults.deleteVault('bor@example.com'), 1);
    expect(await list(bor), isEmpty);
    expect((await bor.call(saveVaultKeys, keys())).isOk, isTrue);
    expect(await list(ana), hasLength(1));
  });
}
