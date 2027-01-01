import 'dart:io';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_server/corsair_server.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

Future<ApiResult<SaveInfoDto>> _put(
  TestBrowser browser,
  String name,
  String? data, {
  int base = 0,
  int format = 1,
}) => browser.call(
  putSave,
  PutSaveRequest(name: name, base: base, format: format, data: data),
);

Future<List<SaveInfoDto>> _list(TestBrowser browser) async =>
    (await browser.call(listSaves, const EmptyPayload())).valueOrNull!.saves;

Future<List<SaveDto>> _get(TestBrowser browser, List<String> names) async =>
    (await browser.call(
      getSaves,
      GetSavesRequest(names: names),
    )).valueOrNull!.saves;

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test('two devices of a player see the same, and nobody else does', () async {
    final server = await openCorsairServer(postgres);
    final (browser, _) = await registerTestPlayer(
      server,
      email: 'two@example.com',
      handle: 'TwoDevices',
    );
    final (other, _) = await registerTestPlayer(
      server,
      email: 'else@example.com',
      handle: 'SomebodyElse',
    );
    final first = (await _put(browser, 'voyage', '{"sea":"1é"}')).valueOrNull!;
    expect(first.revision, 1);
    expect(first.size, 13, reason: 'in bytes');
    final arena = (await _put(browser, 'arena', '{}')).valueOrNull!;
    expect(await _list(browser), [first, arena]);
    expect(await _get(browser, ['voyage', 'never']), [
      const SaveDto(
        name: 'voyage',
        revision: 1,
        format: 1,
        data: '{"sea":"1é"}',
      ),
    ]);
    expect(await _list(other), isEmpty);
    expect(await _get(other, ['voyage']), isEmpty);
    // It starts at the beginning for each player.
    expect((await _put(other, 'voyage', 'x')).valueOrNull?.revision, 1);

    final gone = (await _put(browser, 'voyage', null, base: 1)).valueOrNull!;
    expect(gone.size, isNull);
    expect(await _list(browser), [arena, gone]);
    expect((await _get(browser, ['voyage'])).single.data, isNull);
    expect((await _put(browser, 'voyage', 'new', base: 3)).isOk, isTrue);
  });

  test('a device that has not seen the last change is refused', () async {
    final server = await openCorsairServer(postgres);
    final (player, _) = await registerTestPlayer(
      server,
      email: 'race@example.com',
      handle: 'RaceSaves',
    );
    final results = await Future.wait([
      for (var n = 0; n < 6; n++) _put(player, 'voyage', '$n'),
    ]);
    expect(results.where((result) => result.isOk), hasLength(1));
    expect(
      {for (final result in results) ?result.errorOrNull?.code},
      {ApiErrorCode.conflict},
    );
    // Different ones don't stop each other, and each has its own revision.
    await Future.wait([for (var n = 0; n < 6; n++) _put(player, 'log:$n', '')]);
    expect(
      [for (final save in await _list(player)) save.revision],
      [1, 2, 3, 4, 5, 6, 7],
    );
    // One that nobody has made yet cannot be changed.
    expect(
      (await _put(player, 'arena', 'x', base: 1)).errorOrNull?.code,
      ApiErrorCode.conflict,
    );
  });

  test('an older app does not replace what it cannot read', () async {
    final server = await openCorsairServer(postgres);
    final (player, _) = await registerTestPlayer(
      server,
      email: 'old@example.com',
      handle: 'OldApp',
    );
    await _put(player, 'voyage', 'new', format: 2);
    for (final data in ['old', null]) {
      expect(
        (await _put(player, 'voyage', data, base: 1)).errorOrNull?.code,
        ApiErrorCode.conflict,
      );
    }
    expect((await _put(player, 'voyage', 'x', base: 1, format: 2)).isOk, true);
  });

  test('bad requests and signed-out players are refused', () async {
    final server = await openCorsairServer(postgres);
    expect(
      (await _put(server.openBrowser(), 'voyage', 'x')).errorOrNull?.code,
      ApiErrorCode.unauthorized,
    );
    final (player, _) = await registerTestPlayer(
      server,
      email: 'bad@example.com',
      handle: 'BadSaves',
    );
    for (final bad in [
      _put(player, '', 'x'),
      _put(player, 'a b', 'x'),
      _put(player, 'é', 'x'),
      _put(player, 'a' * 121, 'x'),
      _put(player, 'a', null),
      _put(player, 'a', 'x', base: -1),
      _put(player, 'a', 'x', format: 0),
      _put(player, 'a', 'x', format: 1 << 40),
      _put(player, 'a', 'a\u0000b'),
      _put(player, 'a', 'x' * (maxSaveLength + 1)),
    ]) {
      expect((await bad).errorOrNull?.code, ApiErrorCode.validationFailed);
    }
    for (final names in [
      <String>[],
      ['a b'],
      [for (var n = 0; n <= maxSavesAtOnce; n++) '$n'],
    ]) {
      final result = await player.call(getSaves, GetSavesRequest(names: names));
      expect(result.errorOrNull?.code, ApiErrorCode.validationFailed);
    }
    expect(await _list(player), isEmpty);
    for (final (n, sign) in ['"', '\u0001', '海'].indexed) {
      expect(
        (await _put(
          player,
          '$n'.padRight(120, 'a'),
          sign * maxSaveLength,
        )).isOk,
        isTrue,
        reason: 'the largest one fits',
      );
    }
    // Together they are too much for one answer, so it has the first ones.
    expect(
      await _get(player, [for (var n = 0; n < 3; n++) '$n'.padRight(120, 'a')]),
      hasLength(2),
    );
    expect(await _get(player, ['2'.padRight(120, 'a')]), hasLength(1));
  });

  test('a full account takes no more, but can change and delete', () async {
    final databaseName = await postgres.createDatabase();
    final server = await openCorsairServer(
      postgres,
      databaseName: databaseName,
    );
    final (_, session) = await registerTestPlayer(
      server,
      email: 'full@example.com',
      handle: 'FullSaves',
    );
    final pool = openDatabase(postgres.url(databaseName));
    addTearDown(pool.close);
    final saves = SaveService(SaveRepository(pool), maxCount: 2, maxBytes: 10);
    Future<ApiErrorCode?> put(String name, String? data, int base) async =>
        (await saves.put(
          session.accountId,
          PutSaveRequest(name: name, base: base, format: 1, data: data),
        )).errorOrNull?.code;
    expect(await put('a', '12345', 0), isNull);
    expect(await put('b', '123456', 0), ApiErrorCode.validationFailed);
    expect(await put('b', '1234é', 0), ApiErrorCode.validationFailed);
    expect(await put('b', '12345', 0), isNull);
    expect(await put('c', '', 0), ApiErrorCode.validationFailed);
    expect(await put('a', '54321', 1), isNull);
    expect(await put('a', null, 3), isNull);
    expect(await put('c', '1', 0), isNull);

    // Of those that are gone, it remembers the last two.
    await put('c', null, 5);
    await put('b', null, 2);
    final all = await saves.list(session.accountId);
    expect(
      [for (final save in all.valueOrNull!.saves) (save.name, save.revision)],
      [('c', 6), ('b', 7)],
    );
    expect(await put('a', 'again', 0), isNull);
  });

  test('the migration runs on a database that has players', () async {
    final pool = openDatabase(postgres.url(await postgres.createDatabase()));
    addTearDown(pool.close);
    final folder = await Directory.systemTemp.createTemp('corsair_before_');
    addTearDown(() => folder.delete(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0019') < 0) {
        file.copySync('${folder.path}/$name');
      }
    }
    final auth = authMigrations(
      Directory('../../packages/realm_auth/migrations'),
    );
    await migrate(pool, [
      auth,
      MigrationSource.fromDirectory('corsair', folder),
    ]);
    await pool.execute(
      "INSERT INTO accounts (email, role) VALUES ('a@example.com', 'member')",
    );
    await migrate(pool, [
      auth,
      MigrationSource.fromDirectory('corsair', Directory('migrations')),
    ]);
    await pool.execute('''
INSERT INTO account_saves (account_id, name, revision, format, data)
SELECT id, 'voyage', 1, 1, '{}' FROM accounts''');
    // They go with the account.
    await pool.execute('DELETE FROM accounts');
    expect(await pool.execute('SELECT name FROM account_saves'), isEmpty);
  });
}
