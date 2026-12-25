import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_server/corsair_server.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test('leaderboard, live matches, and active match require auth', () async {
    final server = await openCorsairServer(postgres);
    final anon = server.openBrowser();

    final lb = await anon.call(
      getLeaderboard,
      const GetLeaderboardRequest(mode: .ranked),
    );
    expect(lb.errorOrNull?.code, ApiErrorCode.unauthorized);

    final live = await anon.call(listLiveMatches, const EmptyPayload());
    expect(live.errorOrNull?.code, ApiErrorCode.unauthorized);

    final active = await anon.call(getMyActiveMatch, const EmptyPayload());
    expect(active.errorOrNull?.code, ApiErrorCode.unauthorized);
  });

  test('leaderboard orders by mode MMR, wins, account_id and clamps limits', () async {
    final server = await openCorsairServer(postgres);
    final (alice, aliceSession) = await registerTestPlayer(
      server,
      email: 'alice@example.com',
      handle: 'Alice',
    );
    final (_, bobSession) = await registerTestPlayer(
      server,
      email: 'bob@example.com',
      handle: 'Bob',
    );
    final (_, caraSession) = await registerTestPlayer(
      server,
      email: 'cara@example.com',
      handle: 'Cara',
    );
    final (_, daveSession) = await registerTestPlayer(
      server,
      email: 'dave@example.com',
      handle: 'Dave',
    );

    final pool = openDatabase(server.database.config.databaseUrl!);
    addTearDown(pool.close);

    // Ranked: Cara (1300) > Bob (1200, 5 wins) > Alice (1200, 2 wins) > Dave (900).
    // Casual: Dave (1400) > Alice (1100) = Bob (1100, tie-break by account_id ASC).
    final updates = [
      (aliceSession.accountId, 1100, 1200, 2, 1),
      (bobSession.accountId, 1100, 1200, 5, 3),
      (caraSession.accountId, 950, 1300, 10, 0),
      (daveSession.accountId, 1400, 900, 1, 8),
    ];
    for (final (id, casual, ranked, wins, losses) in updates) {
      await pool.execute(
        Sql.named('''
UPDATE player_profiles
SET mmr_casual = @casual, mmr_ranked = @ranked, wins = @wins, losses = @losses
WHERE account_id = @id:uuid'''),
        parameters: {
          'id': id,
          'casual': casual,
          'ranked': ranked,
          'wins': wins,
          'losses': losses,
        },
      );
    }

    final rankedRes = await alice.call(
      getLeaderboard,
      const GetLeaderboardRequest(mode: .ranked),
    );
    expect(rankedRes.isOk, isTrue);
    final ranked = rankedRes.valueOrNull!;
    expect(ranked.mode, QueueMode.ranked);
    expect(
      ranked.entries.map((e) => (e.rank, e.handle, e.mmr, e.wins, e.losses)),
      [
        (1, 'Cara', 1300, 10, 0),
        (2, 'Bob', 1200, 5, 3),
        (3, 'Alice', 1200, 2, 1),
        (4, 'Dave', 900, 1, 8),
      ],
    );

    final casualRes = await alice.call(
      getLeaderboard,
      const GetLeaderboardRequest(mode: .casual),
    );
    expect(casualRes.isOk, isTrue);
    final casual = casualRes.valueOrNull!.entries;
    expect(casual.first.handle, 'Dave');
    expect(casual.last.handle, 'Cara');

    // Limit clamping: 0 and negative clamp to 1; 2 returns 2.
    final zeroLimit = await alice.call(
      getLeaderboard,
      const GetLeaderboardRequest(mode: .ranked, limit: 0),
    );
    expect(zeroLimit.valueOrNull!.entries, hasLength(1));

    final negativeLimit = await alice.call(
      getLeaderboard,
      const GetLeaderboardRequest(mode: .ranked, limit: -5),
    );
    expect(negativeLimit.valueOrNull!.entries, hasLength(1));

    final twoLimit = await alice.call(
      getLeaderboard,
      const GetLeaderboardRequest(mode: .ranked, limit: 2),
    );
    expect(twoLimit.valueOrNull!.entries.map((e) => e.handle), ['Cara', 'Bob']);

    // Seed 100 extra profiles to verify upper clamp at 100 when requesting 500.
    for (var i = 0; i < 100; i++) {
      final padded = i.toString().padLeft(3, '0');
      await pool.execute(
        Sql.named('''
WITH acc AS (
  INSERT INTO accounts (email, role)
  VALUES (@email, 'member')
  RETURNING id
)
INSERT INTO player_profiles (account_id, handle, avatar_seed)
SELECT id, @handle, 1 FROM acc'''),
        parameters: {
          'email': 'seed-$padded@example.com',
          'handle': 'Seed$padded',
        },
      );
    }

    final overLimit = await alice.call(
      getLeaderboard,
      const GetLeaderboardRequest(mode: .ranked, limit: 500),
    );
    expect(overLimit.valueOrNull!.entries, hasLength(100));
  });

  test('live matches exclude private/finished matches and active match detects p1, p2, and none', () async {
    final server = await openCorsairServer(postgres);
    final (p1, p1Session) = await registerTestPlayer(
      server,
      email: 'p1@example.com',
      handle: 'CaptainRed',
    );
    final (p2, p2Session) = await registerTestPlayer(
      server,
      email: 'p2@example.com',
      handle: 'CaptainBlue',
    );
    final (bystander, _) = await registerTestPlayer(
      server,
      email: 'other@example.com',
      handle: 'Bystander',
    );
    final deckRed = buildStarterDeck(.red);
    final deckBlue = buildStarterDeck(.blue);

    // Initially nobody has an active match.
    expect(
      (await p1.call(
        getMyActiveMatch,
        const EmptyPayload(),
      )).valueOrNull!.match,
      isNull,
    );

    // Create an active public match and record one action so actionCount == 1.
    final publicOlder = (await server.database.matches.createMatch(
      mode: 'ranked',
      p1AccountId: p1Session.accountId,
      p2AccountId: p2Session.accountId,
      p1Deck: deckRed,
      p2Deck: deckBlue,
    )).valueOrNull!;
    final chooserSeat =
        publicOlder.state.pendingPrompt?.player ??
        publicOlder.state.activePlayer;
    final chooserAccountId = chooserSeat == .p1
        ? p1Session.accountId
        : p2Session.accountId;
    final actionRes = await server.database.matches.submitAction(
      matchId: publicOlder.meta.id,
      accountId: chooserAccountId,
      expectedSequence: 0,
      action: const ChooseTurnOrderAction(goFirst: true),
    );
    expect(actionRes, isA<MatchActionAccepted>());

    // Create a private active match (allowSpectators: false) for bystander check.
    final (_, p3Session) = await registerTestPlayer(
      server,
      email: 'p3@example.com',
      handle: 'CaptainGreen',
    );
    final privateMatch = (await server.database.matches.createMatch(
      mode: 'room',
      p1AccountId: p3Session.accountId,
      p2AccountId: p2Session.accountId,
      p1Deck: buildStarterDeck(.green),
      p2Deck: deckBlue,
      allowSpectators: false,
    )).valueOrNull!;

    // Create a finished public match that must not appear in live or active.
    final finished = (await server.database.matches.createMatch(
      mode: 'casual',
      p1AccountId: p3Session.accountId,
      p2AccountId: p1Session.accountId,
      p1Deck: buildStarterDeck(.green),
      p2Deck: deckRed,
    )).valueOrNull!;
    await server.database.matches.forfeitDisconnected(finished.meta.id, .p2);

    // Ensure a second newer public match sorts ahead of publicOlder.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final publicNewer = (await server.database.matches.createMatch(
      mode: 'casual',
      p1AccountId: p3Session.accountId,
      p2AccountId: p1Session.accountId,
      p1Deck: buildStarterDeck(.green),
      p2Deck: deckRed,
    )).valueOrNull!;

    final liveRes = await bystander.call(listLiveMatches, const EmptyPayload());
    expect(liveRes.isOk, isTrue);
    final live = liveRes.valueOrNull!.matches;
    expect(live.map((m) => m.matchId), [
      publicNewer.meta.id,
      publicOlder.meta.id,
    ]);
    expect(live.map((m) => m.matchId), isNot(contains(privateMatch.meta.id)));
    expect(live.map((m) => m.matchId), isNot(contains(finished.meta.id)));

    final olderDto = live.last;
    expect(olderDto.mode, 'ranked');
    expect(olderDto.p1Handle, 'CaptainRed');
    expect(olderDto.p2Handle, 'CaptainBlue');
    expect(olderDto.actionCount, 1);

    // p1's most recent active match is publicNewer where p1 is seat p2.
    final p1Active = (await p1.call(
      getMyActiveMatch,
      const EmptyPayload(),
    )).valueOrNull!.match!;
    expect(p1Active.matchId, publicNewer.meta.id);
    expect(p1Active.seat, PlayerSeat.p2);
    expect(p1Active.opponentHandle, 'CaptainGreen');

    // p2's most recent active match is privateMatch where p2 is seat p2.
    final p2Active = (await p2.call(
      getMyActiveMatch,
      const EmptyPayload(),
    )).valueOrNull!.match!;
    expect(p2Active.matchId, privateMatch.meta.id);
    expect(p2Active.seat, PlayerSeat.p2);
    expect(p2Active.opponentHandle, 'CaptainGreen');

    // Forfeit privateMatch and check p2 falls back to publicOlder as seat p2.
    await server.database.matches.forfeitDisconnected(
      privateMatch.meta.id,
      .p1,
    );
    final p2Fallback = (await p2.call(
      getMyActiveMatch,
      const EmptyPayload(),
    )).valueOrNull!.match!;
    expect(p2Fallback.matchId, publicOlder.meta.id);
    expect(p2Fallback.seat, PlayerSeat.p2);
    expect(p2Fallback.opponentHandle, 'CaptainRed');

    // Check seat p1 detection on p1's side after finishing publicNewer.
    await server.database.matches.forfeitDisconnected(publicNewer.meta.id, .p2);
    final p1Fallback = (await p1.call(
      getMyActiveMatch,
      const EmptyPayload(),
    )).valueOrNull!.match!;
    expect(p1Fallback.matchId, publicOlder.meta.id);
    expect(p1Fallback.seat, PlayerSeat.p1);
    expect(p1Fallback.opponentHandle, 'CaptainBlue');

    // Bystander has no active match.
    expect(
      (await bystander.call(
        getMyActiveMatch,
        const EmptyPayload(),
      )).valueOrNull!.match,
      isNull,
    );
  });
}
