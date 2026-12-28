import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_server/corsair_server.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test('tells each player how their finished matches ended for them', () async {
    final server = await openCorsairServer(postgres);
    final (ann, annSession) = await registerTestPlayer(
      server,
      email: 'ann@example.com',
      handle: 'Ann',
    );
    final (ben, benSession) = await registerTestPlayer(
      server,
      email: 'ben@example.com',
      handle: 'Ben',
    );
    final (cleo, _) = await registerTestPlayer(
      server,
      email: 'cleo@example.com',
      handle: 'Cleo',
    );
    final matches = server.database.matches;
    final red = buildStarterDeck(.red);
    final blue = buildStarterDeck(.blue);

    /// A match between Ann (`p1`, red) and Ben (`p2`, blue).
    Future<(String, PlayerSeat)> play({
      bool? goFirst,
      String mode = 'ranked',
    }) async {
      final match = (await matches.createMatch(
        mode: mode,
        p1AccountId: annSession.accountId,
        p2AccountId: benSession.accountId,
        p1Deck: red,
        p2Deck: blue,
      )).valueOrNull!;
      final chooser = match.state.pendingPrompt!.player;
      if (goFirst != null) {
        await matches.submitAction(
          matchId: match.meta.id,
          accountId: chooser == .p1
              ? annSession.accountId
              : benSession.accountId,
          expectedSequence: 0,
          action: ChooseTurnOrderAction(goFirst: goFirst),
        );
      }
      return (match.meta.id, chooser);
    }

    Future<Map<String, PlayedResult>> resultsOf(TestBrowser browser) async {
      final answer = await browser.call(listMatchResults, const EmptyPayload());
      return {
        for (final result in answer.valueOrNull!.results) result.id: result,
      };
    }

    // Each choice, and a match that ends before anybody chose.
    final firsts = <String, PlayerSeat?>{};
    for (final goFirst in [true, false, null]) {
      final (id, chooser) = await play(goFirst: goFirst);
      firsts[id] = switch (goFirst) {
        true => chooser,
        false => chooser.opponent,
        null => null,
      };
      await matches.forfeitDisconnected(id, .p2);
    }
    final (lost, _) = await play(goFirst: true, mode: 'room');
    await matches.forfeitDisconnected(lost, .p1);
    // One that nobody won, and one that is going on.
    final (abandoned, _) = await play(goFirst: true);
    final pool = openDatabase(server.database.config.databaseUrl!);
    addTearDown(pool.close);
    await MatchRepository(pool)
        .abandonMatch(abandoned, endedAt: DateTime.now());
    await play(goFirst: true);

    final ofAnn = await resultsOf(ann);
    final ofBen = await resultsOf(ben);
    expect(ofAnn.keys.toSet(), {...firsts.keys, lost});
    expect(ofBen.keys.toSet(), ofAnn.keys.toSet());
    for (final MapEntry(key: id, value: first) in firsts.entries) {
      expect(ofAnn[id]!.won, isTrue);
      expect(ofBen[id]!.won, isFalse);
      expect(ofAnn[id]!.wentFirst, first == null ? null : first == .p1);
      expect(ofBen[id]!.wentFirst, first == null ? null : first == .p2);
    }
    expect(ofAnn.keys.first, lost, reason: 'the newest comes first');
    final own = ofBen[lost]!;
    expect(own.won, isTrue);
    expect(own.mode, 'room');
    expect(own.isAgainstBot, isFalse);
    expect(own.deckName, blue.name);
    expect(own.leaderId, blue.leaderId);
    expect(own.opponentLeaderId, red.leaderId);
    expect(
      DateTime.now().millisecondsSinceEpoch - own.startedAt,
      inInclusiveRange(0, 600000),
    );

    expect(await resultsOf(cleo), isEmpty);
    final anybody = await server.openBrowser().call(
      listMatchResults,
      const EmptyPayload(),
    );
    expect(anybody.errorOrNull?.code, ApiErrorCode.unauthorized);
  });
}
