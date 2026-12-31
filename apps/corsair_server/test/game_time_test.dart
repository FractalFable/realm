import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_server/corsair_server.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_server_kit/realm_server_kit.dart' show openDatabase;
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

void main() {
  late TestPostgres postgres;
  late RunningCorsairServer server;
  late Pool<void> pool;
  late DateTime now;
  late String ada;
  late String ben;

  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  setUp(() async {
    now = DateTime.utc(2026, 12, 31, 20);
    final name = await postgres.createDatabase();
    server = await openCorsairServer(
      postgres,
      databaseName: name,
      clock: () => now,
    );
    pool = openDatabase(postgres.url(name));
    addTearDown(pool.close);
    (ada, ben) = (
      (await registerTestPlayer(
        server,
        email: 'ada@example.com',
        handle: 'Ada',
      )).$2.accountId,
      (await registerTestPlayer(
        server,
        email: 'ben@example.com',
        handle: 'Ben',
      )).$2.accountId,
    );
  });

  Future<ActiveMatch> begin({
    PlayerSeat? chooser,
    Duration? limit = TournamentRules.gameTime,
  }) async {
    final row = await pool.runTx(
      (tx) => server.database.matches.insertValidatedMatch(
        tx,
        mode: 'tournament',
        p1AccountId: ada,
        p2AccountId: ben,
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        allowSpectators: true,
        allowCoach: false,
        turnOrderChooser: chooser,
        limit: limit,
      ),
    );
    return (await server.database.matches.loadMatch(row.valueOrNull!.id))!;
  }

  test('one player can be the one who says who goes first', () async {
    for (final seat in PlayerSeat.values) {
      for (var i = 0; i < 4; i++) {
        final match = await begin(chooser: seat);
        expect(match.state.waitsFor, seat);
        await pool.execute(
          "UPDATE matches SET status = 'finished', ended_at = now()",
        );
      }
    }
  });

  test('a game that takes too long gets last turns, and then ends', () async {
    final matches = server.database.matches;
    final free = await begin(limit: null);
    final match = await begin();
    now = now.add(TournamentRules.gameTime - const Duration(seconds: 1));
    expect(await matches.listTimed(), [match.meta.id]);
    expect(await matches.enforceTime(match.meta.id), isNull);

    now = now.add(const Duration(seconds: 1));
    await server.database.matchSockets.enforceTime();
    expect(match.meta.lastTurn, TournamentRules.lastTurns);
    expect(match.state.isGameOver, isFalse);
    expect(await matches.enforceTime(match.meta.id), isNull);

    now = now.add(TournamentRules.lastTurnsTime);
    await server.database.matchSockets.enforceTime();
    expect(match.state.endReason, EndReason.roundTime);
    final row = await server.database.matchRepository.findById(match.meta.id);
    expect(
      (row!.isFinished, row.endReason, row.winnerSeat),
      (true, EndReason.roundTime, match.state.winner),
    );
    expect(await matches.listTimed(), isEmpty);
    expect((await matches.loadMatch(free.meta.id))!.state.isGameOver, isFalse);
  });

  test('the last turn ends the game with the move that ends it', () async {
    final matches = server.database.matches;
    var match = await begin();
    for (var i = 0; i < 60 && !match.state.isGameOver; i++) {
      if (match.state.turnNumber == 2 && match.meta.lastTurn == null) {
        now = now.add(TournamentRules.gameTime);
        await matches.enforceTime(match.meta.id);
        expect(match.meta.lastTurn, 5);
      }
      final seat = match.state.waitsFor!;
      final outcome = await matches.submitAction(
        matchId: match.meta.id,
        accountId: seat == .p1 ? ada : ben,
        expectedSequence: match.state.sequence,
        action: match.state.pendingPrompt == null
            ? const EndMainPhaseAction()
            : SoloBot(server.database.catalog).chooseAction(match.state, seat),
      );
      match = switch (outcome) {
        MatchActionAccepted(:final match) => match,
        MatchActionRejected(:final message) => fail(message.message),
      };
    }
    expect(match.state.endReason, EndReason.roundTime);
    expect(match.state.turnNumber, 6);
  });

  test('the card of the turn after the last one does not count', () async {
    final matches = server.database.matches;
    // With the same Life, the deck decides. Here, both decks are as large at the
    // end of the last turn, or the one who drew last has one card less.
    for (var i = 0; i < 4; i++) {
      var match = await begin();
      GameState? before;
      while (!match.state.isGameOver) {
        if (match.state.turnNumber == 1 && match.meta.lastTurn == null) {
          now = now.add(TournamentRules.gameTime);
          await matches.enforceTime(match.meta.id);
        }
        final seat = match.state.waitsFor!;
        before = match.state;
        final outcome = await matches.submitAction(
          matchId: match.meta.id,
          accountId: seat == .p1 ? ada : ben,
          expectedSequence: match.state.sequence,
          action: match.state.pendingPrompt == null
              ? const EndMainPhaseAction()
              : SoloBot(server.database.catalog).chooseAction(before, seat),
        );
        match = (outcome as MatchActionAccepted).match;
      }
      expect(before!.turnNumber, match.meta.lastTurn);
      expect(match.state.winner, TournamentRules.winnerOnTime(before));
    }
  });

  test('one that fails stops no other, and ends later', () async {
    final matches = server.database.matches;
    final broken = await begin();
    await pool.execute("UPDATE matches SET pack_version = 'x'");
    // The database does not take the end of this one at first.
    await pool.execute(r'''
CREATE FUNCTION refuse() RETURNS trigger LANGUAGE plpgsql AS
$$ BEGIN RAISE EXCEPTION 'no'; END $$''');
    await pool.execute('''
CREATE TRIGGER refuse BEFORE UPDATE ON matches FOR EACH ROW
WHEN (NEW.status = 'finished' AND NEW.pack_version = 'x')
EXECUTE FUNCTION refuse()''');
    final other = await begin();
    await expectLater(
      matches.giveUp(matchId: broken.meta.id, accountId: ada),
      throwsA(isA<ServerException>()),
    );
    expect(broken.state.winner, PlayerSeat.p2);
    now = now.add(TournamentRules.gameTime);
    await server.database.matchSockets.enforceTime();
    expect(other.meta.lastTurn, isNotNull);
    expect(await matches.listTimed(), hasLength(2));

    await pool.execute('DROP TRIGGER refuse ON matches');
    await server.database.matchSockets.enforceTime();
    final row = await server.database.matchRepository.findById(broken.meta.id);
    expect((row!.isFinished, row.winnerSeat), (true, PlayerSeat.p2));
    expect(await matches.listTimed(), [other.meta.id]);
  });

  test(
    'a match that was decided when the server stopped has its winner',
    () async {
      final match = await begin();
      final conceded = GameEngine(server.database.catalog)
          .applyAction(match.state, .p1, const ConcedeAction());
      expect(conceded, isA<EngineOk<GameState>>());
      await server.database.matchRepository.appendAction(
        matchId: match.meta.id,
        seq: match.state.sequence + 1,
        actor: .p1,
        action: const ConcedeAction(),
        createdAt: now,
      );
      await server.database.matches.closeUnplayableMatches();
      final row = await server.database.matchRepository.findById(match.meta.id);
      expect((row!.isFinished, row.winnerSeat), (true, PlayerSeat.p2));
    },
  );
}
