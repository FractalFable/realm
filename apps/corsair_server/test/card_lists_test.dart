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

const _none = CardCounts();

CardCountsChange _change(
  String cardId,
  CardCounts after, [
  CardCounts before = _none,
]) => CardCountsChange(cardId: cardId, before: before, after: after);

Future<ApiResult<CardListsDto>> _send(
  TestBrowser browser,
  List<CardCountsChange> changes,
) => browser.call(changeCardLists, ChangeCardListsRequest(changes: changes));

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

    const first = CardCounts(owned: 1, wanted: 2, toBuy: 3);
    final saved = await _send(alice, [
      _change('EX01-001', first),
      // From a pack that only this player has.
      _change('MY-PACK-9_P1', const CardCounts(wanted: 1)),
    ]);
    expect(saved.valueOrNull?.lists.counts, hasLength(2));
    expect((await listsOf(alice))['EX01-001'], first);
    expect(await listsOf(bob), CardLists());

    // A card without any count goes away.
    await _send(alice, [
      _change('MY-PACK-9_P1', _none, const CardCounts(wanted: 1)),
      _change('EX01-001', const CardCounts(owned: 4), first),
    ]);
    expect(
      await listsOf(alice),
      CardLists({'EX01-001': const CardCounts(owned: 4)}),
    );
  });

  test(
    'a change from old counts changes nothing, a repeated one is fine',
    () async {
      final server = await openCorsairServer(postgres);
      final (player, _) = await registerTestPlayer(
        server,
        email: 'twice@example.com',
        handle: 'TwoDevices',
      );
      final change = [_change('EX01-001', const CardCounts(owned: 1))];
      expect((await _send(player, change)).isOk, isTrue);
      expect((await _send(player, change)).isOk, isTrue, reason: 'sent again');

      final late = await _send(player, [
        _change('EX01-002', const CardCounts(owned: 1)),
        _change('EX01-001', const CardCounts(wanted: 1)),
      ]);
      expect(late.errorOrNull?.code, ApiErrorCode.conflict);
      expect(
        await listsOf(player),
        CardLists({'EX01-001': const CardCounts(owned: 1)}),
        reason: 'all or none',
      );
    },
  );

  test('of many changes at the same time only one wins', () async {
    final server = await openCorsairServer(postgres);
    final (player, _) = await registerTestPlayer(
      server,
      email: 'race@example.com',
      handle: 'RaceLists',
    );
    final results = await Future.wait([
      for (var n = 1; n <= 8; n++)
        _send(player, [_change('EX01-001', CardCounts(toBuy: n))]),
    ]);
    expect(results.where((r) => r.isOk), hasLength(1));
    expect(
      (await listsOf(player))['EX01-001'],
      results.firstWhere((r) => r.isOk).valueOrNull!.lists['EX01-001'],
    );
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
    const one = CardCounts(owned: 1);
    expect(
      (await _send(stranger, [_change('A', one)])).errorOrNull?.code,
      ApiErrorCode.unauthorized,
    );

    final (player, _) = await registerTestPlayer(
      server,
      email: 'bad@example.com',
      handle: 'BadLists',
    );
    for (final bad in [
      <CardCountsChange>[],
      [for (var n = 0; n <= maxCardListChanges; n++) _change('A-$n', one)],
      [_change('A', one), _change('A', one)],
      [_change('', one)],
      [_change('A\u0000', one)],
      [_change('A', const CardCounts(owned: -1))],
      [_change('A', const CardCounts(wanted: maxListedCopies + 1))],
    ]) {
      expect(
        (await _send(player, bad)).errorOrNull?.code,
        ApiErrorCode.validationFailed,
      );
    }
    expect(await listsOf(player), CardLists());
    expect(
      (await _send(player, [
        for (var n = 0; n < maxCardListChanges; n++)
          _change('A-$n'.padRight(maxListedCardIdLength, 'X'), one),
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
    const one = CardCounts(owned: 1);
    expect(
      (await _send(player, [_change('ONE-MORE', one)])).errorOrNull?.code,
      ApiErrorCode.validationFailed,
    );
    expect(
      (await _send(player, [
        _change('FULL-1', _none, one),
        _change('ONE-MORE', one),
      ])).isOk,
      isTrue,
    );
  });

  test('the migration runs on a database that has players and decks', () async {
    final pool = openDatabase(postgres.url(await postgres.createDatabase()));
    addTearDown(pool.close);
    final folder = await Directory.systemTemp.createTemp('corsair_before_');
    addTearDown(() => folder.delete(recursive: true));
    for (final file in Directory('migrations').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo('0006') < 0) {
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
INSERT INTO decks (owner_account_id, name, leader_card_id, main_deck_jsonb, is_valid)
SELECT id, 'Old', 'EX01-001', '[]', false FROM player''');
    await migrate(pool, [
      auth,
      MigrationSource.fromDirectory('corsair', Directory('migrations')),
    ]);
    expect(await pool.execute('SELECT id FROM decks'), hasLength(1));
    expect(await pool.execute('SELECT card_id FROM card_lists'), isEmpty);
  });
}
