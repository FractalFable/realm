import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

var _requests = 0;

/// A different one each time.
String _newId() => '${++_requests}'.padLeft(32, '0');

Future<ApiResult<CardListsDto>> _send(
  TestBrowser browser,
  List<CardStep> steps, {
  String? id,
}) => browser.call(
  changeCardLists,
  ChangeCardListsRequest(id: id ?? _newId(), steps: steps),
);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  Future<CardLists> listsOf(TestBrowser browser) async => (await browser.call(
    getCardLists,
    const EmptyPayload(),
  )).valueOrNull!.lists;

  test('each player keeps lists of their own', () async {
    final server = await openCorsairServer(postgres);
    final (alice, _) = await registerTestPlayer(
      server,
      email: 'alice@example.com',
      handle: 'AliceLists',
    );
    final (bob, _) = await registerTestPlayer(
      server,
      email: 'bob@example.com',
      handle: 'BobLists',
    );
    expect(await listsOf(alice), CardLists());

    final saved = await _send(alice, const [
      CardStep('EX01-001', owned: 1, wanted: 2, toBuy: 3),
      // From a pack that only this player has.
      CardStep('MY-PACK-9_P1', wanted: 1),
    ]);
    expect(saved.valueOrNull?.lists.counts, hasLength(2));
    expect(
      (await listsOf(alice))['EX01-001'],
      const CardCounts(owned: 1, wanted: 2, toBuy: 3),
    );
    expect(await listsOf(bob), CardLists());

    // A card without any count goes away, and nothing gets below zero.
    await _send(alice, const [
      CardStep('MY-PACK-9_P1', wanted: -1),
      CardStep('EX01-001', owned: 3, wanted: -2, toBuy: -9),
      CardStep('EX01-002', owned: -1),
    ]);
    expect(
      await listsOf(alice),
      CardLists({'EX01-001': const CardCounts(owned: 4)}),
    );
  });

  test(
    'a request counts once for each player, however often it comes',
    () async {
      final server = await openCorsairServer(postgres);
      final (player, _) = await registerTestPlayer(
        server,
        email: 'twice@example.com',
        handle: 'SentTwice',
      );
      final (other, _) = await registerTestPlayer(
        server,
        email: 'other@example.com',
        handle: 'SameRequest',
      );
      const step = [CardStep('EX01-001', owned: 1)];
      final id = _newId();
      await _send(player, step, id: id);
      await _send(player, const [CardStep('EX01-001', owned: 1)]);
      final again = await Future.wait([
        for (var n = 0; n < 4; n++) _send(player, step, id: id),
      ]);
      expect(again.map((r) => r.valueOrNull?.lists['EX01-001'].owned), [
        for (var n = 0; n < 4; n++) 2,
      ]);
      expect((await _send(other, step, id: id)).valueOrNull?.lists.counts, {
        'EX01-001': const CardCounts(owned: 1),
      });
    },
  );

  test('steps of several devices at the same time add up', () async {
    final server = await openCorsairServer(postgres);
    final (player, _) = await registerTestPlayer(
      server,
      email: 'race@example.com',
      handle: 'RaceLists',
    );
    final results = await Future.wait([
      for (var n = 1; n <= 8; n++)
        _send(player, [
          const CardStep('EX01-001', toBuy: 1),
          CardStep('B-$n', owned: 1),
        ]),
    ]);
    expect(results.every((r) => r.isOk), isTrue);
    final lists = await listsOf(player);
    expect(lists['EX01-001'].toBuy, 8);
    expect(lists.counts, hasLength(9));
  });

  test('bad changes and signed-out players are refused', () async {
    final server = await openCorsairServer(postgres);
    final stranger = server.openBrowser();
    expect(
      (await stranger.call(
        getCardLists,
        const EmptyPayload(),
      )).errorOrNull?.code,
      ApiErrorCode.unauthorized,
    );
    CardStep one(String cardId) => CardStep(cardId, owned: 1);
    expect(
      (await _send(stranger, [one('A')])).errorOrNull?.code,
      ApiErrorCode.unauthorized,
    );

    final (player, _) = await registerTestPlayer(
      server,
      email: 'bad@example.com',
      handle: 'BadLists',
    );
    for (final bad in [
      <CardStep>[],
      [for (var n = 0; n <= maxCardListChanges; n++) one('A-$n')],
      [one('A'), one('A')],
      [one('')],
      [one('A\u0000')],
      [one('A\uD800')],
      [const CardStep('A', owned: -maxListedCopies - 1)],
      [const CardStep('A', wanted: maxListedCopies + 1)],
    ]) {
      expect(
        (await _send(player, bad)).errorOrNull?.code,
        ApiErrorCode.validationFailed,
      );
    }
    expect(
      (await _send(player, [one('A')], id: 'x')).errorOrNull?.code,
      ApiErrorCode.validationFailed,
    );
    expect(await listsOf(player), CardLists());
    expect(
      (await _send(player, [
        for (var n = 0; n < maxCardListChanges; n++)
          one('A-$n'.padRight(maxListedCardIdLength, 'X')),
      ])).isOk,
      isTrue,
      reason: 'the largest request fits',
    );
  });

  test('full lists take no new card, but can still change', () async {
    final databaseName = await postgres.createDatabase();
    final server = await openCorsairServer(
      postgres,
      databaseName: databaseName,
    );
    final (player, session) = await registerTestPlayer(
      server,
      email: 'full@example.com',
      handle: 'FullLists',
    );
    final pool = openDatabase(postgres.url(databaseName));
    addTearDown(pool.close);
    await pool.execute(
      Sql.named('''
INSERT INTO card_lists (account_id, card_id, owned, wanted, to_buy)
SELECT @account:uuid, 'FULL-' || n, 1, 0, 0
FROM generate_series(1, @count:int4) n'''),
      parameters: {'account': session.accountId, 'count': maxListedCards},
    );
    const more = [CardStep('ONE-MORE', owned: 1)];
    final id = _newId();
    expect(
      (await _send(player, more, id: id)).errorOrNull?.code,
      ApiErrorCode.validationFailed,
    );
    expect(
      (await _send(player, const [CardStep('FULL-1', owned: -1)])).isOk,
      isTrue,
    );
    // It was refused and not made, so its ID is not used up.
    final retried = await _send(player, more, id: id);
    expect(retried.valueOrNull?.lists['ONE-MORE'].owned, 1);

    await pool.execute('''
UPDATE card_list_requests SET made_at = now() - 181 * interval '1 day'
''');
    await _send(player, const [CardStep('FULL-2', owned: 1)]);
    expect(
      await pool.execute('SELECT request_id FROM card_list_requests'),
      hasLength(1),
      reason: 'old ones go away',
    );
  });

  test('the migration runs on a database that has players and lists', () async {
    final pool = openDatabase(postgres.url(await postgres.createDatabase()));
    addTearDown(pool.close);
    final folder = await Directory.systemTemp.createTemp('corsair_before_');
    addTearDown(() => folder.delete(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0007') < 0) {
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
    await pool.execute('''
WITH player AS (
  INSERT INTO accounts (email, role) VALUES ('old@example.com', 'member')
  RETURNING id
)
INSERT INTO card_lists (account_id, card_id, owned, wanted, to_buy)
SELECT id, 'EX01-001', 1, 0, 0 FROM player''');
    await migrate(pool, [
      auth,
      MigrationSource.fromDirectory('corsair', Directory('migrations')),
    ]);
    expect(await pool.execute('SELECT card_id FROM card_lists'), hasLength(1));
    expect(
      await pool.execute('SELECT request_id FROM card_list_requests'),
      isEmpty,
    );
  });
}
