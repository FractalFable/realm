import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

const _activeMatchError =
    'Finish or rejoin your active match before starting another.';

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test('createRoom, joinRoom, and enqueue return 409 while player has an active match', () async {
    final server = await openCorsairServer(postgres);
    final (p1, _) = await registerTestPlayer(
      server,
      email: 'guard-p1@example.com',
      handle: 'GuardP1',
    );
    final (p2, _) = await registerTestPlayer(
      server,
      email: 'guard-p2@example.com',
      handle: 'GuardP2',
    );
    final (p3, _) = await registerTestPlayer(
      server,
      email: 'guard-p3@example.com',
      handle: 'GuardP3',
    );

    final d1 = await saveStarterDeck(p1);
    final d2 = await saveStarterDeck(p2, color: .blue);
    final d3 = await saveStarterDeck(p3, color: .green);

    // P3 opens a waiting room so P1/P2 can try joining it while busy.
    final openRoom = (await p3.call(
      createRoom,
      CreateRoomRequest(
        title: 'Open Table',
        visibility: .publicRoom,
        deckId: d3.id,
      ),
    )).valueOrNull!;

    // P1 and P2 start an active room match.
    final busyRoom = (await p1.call(
      createRoom,
      CreateRoomRequest(
        title: 'Busy Table',
        visibility: .publicRoom,
        deckId: d1.id,
      ),
    )).valueOrNull!;
    final joined = (await p2.call(
      joinRoom,
      JoinRoomRequest(code: busyRoom.code, deckId: d2.id),
    )).valueOrNull!;
    final activeMatchId = joined.matchId!;

    for (final (browser, deck) in [(p1, d1), (p2, d2)]) {
      final createBlocked = await browser.call(
        createRoom,
        CreateRoomRequest(
          title: 'Second Table',
          visibility: .publicRoom,
          deckId: deck.id,
        ),
      );
      expect(createBlocked.errorOrNull?.code, ApiErrorCode.conflict);
      expect(createBlocked.errorOrNull?.message, _activeMatchError);

      final joinBlocked = await browser.call(
        joinRoom,
        JoinRoomRequest(code: openRoom.code, deckId: deck.id),
      );
      expect(joinBlocked.errorOrNull?.code, ApiErrorCode.conflict);
      expect(joinBlocked.errorOrNull?.message, _activeMatchError);

      final queueBlocked = await browser.call(
        enqueueMatchmaking,
        EnqueueMatchmakingRequest(mode: .casual, deckId: deck.id),
      );
      expect(queueBlocked.errorOrNull?.code, ApiErrorCode.conflict);
      expect(queueBlocked.errorOrNull?.message, _activeMatchError);
    }

    // After the active match finishes, both players can create/join/queue again.
    await server.database.matches.forfeitDisconnected(activeMatchId, .p2);

    final createAfter = await p1.call(
      createRoom,
      CreateRoomRequest(
        title: 'After Match',
        visibility: .publicRoom,
        deckId: d1.id,
      ),
    );
    expect(createAfter.isOk, isTrue);

    final queueAfter = await p2.call(
      enqueueMatchmaking,
      EnqueueMatchmakingRequest(mode: .casual, deckId: d2.id),
    );
    expect(queueAfter.isOk, isTrue);

    // Clean up P2's queue ticket so P2 can join P3's room.
    await p2.call(cancelMatchmaking, const EmptyPayload());
    final joinAfter = await p2.call(
      joinRoom,
      JoinRoomRequest(code: openRoom.code, deckId: d2.id),
    );
    expect(joinAfter.isOk, isTrue);
  });

  test('waiting rooms older than staleRoomTtl expire on list/create/join while active rooms remain', () async {
    var now = DateTime.utc(2026, 12, 25, 14);
    final server = await openCorsairServer(
      postgres,
      staleRoomTtl: const Duration(minutes: 10),
      clock: () => now,
    );
    final (host, _) = await registerTestPlayer(
      server,
      email: 'stale-host@example.com',
      handle: 'StaleHost',
    );
    final (guest, _) = await registerTestPlayer(
      server,
      email: 'stale-guest@example.com',
      handle: 'StaleGuest',
    );
    final hostDeck = await saveStarterDeck(host);
    final guestDeck = await saveStarterDeck(guest, color: .blue);
    final (other, _) = await registerTestPlayer(
      server,
      email: 'stale-other@example.com',
      handle: 'StaleOther',
    );

    // Create a waiting room and an active room at t=0.
    final waitingList = (await other.call(
      createRoom,
      const CreateRoomRequest(
        title: 'Stale on List',
        visibility: .publicRoom,
        deckId: 'starter-red',
      ),
    )).valueOrNull!;
    final activeRoom = (await host.call(
      createRoom,
      CreateRoomRequest(
        title: 'Active Table',
        visibility: .publicRoom,
        deckId: hostDeck.id,
      ),
    )).valueOrNull!;
    final activeJoined = (await guest.call(
      joinRoom,
      JoinRoomRequest(code: activeRoom.code, deckId: guestDeck.id),
    )).valueOrNull!;

    // At exactly t=10m (not strictly older than TTL), waiting room still appears.
    now = now.add(const Duration(minutes: 10));
    final atTtlRes = await host.call(listRooms, const EmptyPayload());
    expect(atTtlRes.isOk, isTrue, reason: '${atTtlRes.errorOrNull}');
    final atTtl = atTtlRes.valueOrNull!;
    expect(atTtl.rooms.map((r) => r.id), contains(waitingList.id));
    expect(atTtl.rooms.map((r) => r.id), contains(activeRoom.id));

    // At t=10m01s, stale waiting room expires on listRooms; active room stays.
    now = now.add(const Duration(seconds: 1));
    final afterListRes = await host.call(listRooms, const EmptyPayload());
    expect(afterListRes.isOk, isTrue, reason: '${afterListRes.errorOrNull}');
    final afterList = afterListRes.valueOrNull!;
    expect(afterList.rooms.map((r) => r.id), isNot(contains(waitingList.id)));
    expect(afterList.rooms.map((r) => r.id), contains(activeRoom.id));

    // Finish active match so host & guest can test createRoom and joinRoom expiry.
    await server.database.matches.forfeitDisconnected(
      activeJoined.matchId!,
      .p2,
    );

    final waitingCreate = (await host.call(
      createRoom,
      CreateRoomRequest(
        title: 'Stale on Create',
        visibility: .publicRoom,
        deckId: hostDeck.id,
      ),
    )).valueOrNull!;
    final waitingJoin = (await host.call(
      createRoom,
      CreateRoomRequest(
        title: 'Stale on Join',
        visibility: .publicRoom,
        deckId: hostDeck.id,
      ),
    )).valueOrNull!;

    // Advance past TTL: joinRoom rejects stale room with 409.
    now = now.add(const Duration(minutes: 11));
    final joinStale = await guest.call(
      joinRoom,
      JoinRoomRequest(code: waitingJoin.code, deckId: guestDeck.id),
    );
    expect(joinStale.errorOrNull?.code, ApiErrorCode.conflict);
    expect(joinStale.errorOrNull?.message, contains('no longer accepting'));

    // Both stale rooms are gone; creating a fresh room leaves only the fresh one.
    final fresh = (await host.call(
      createRoom,
      CreateRoomRequest(
        title: 'Fresh Table',
        visibility: .publicRoom,
        deckId: hostDeck.id,
      ),
    )).valueOrNull!;
    final finalRooms = (await guest.call(
      listRooms,
      const EmptyPayload(),
    )).valueOrNull!;
    expect(
      finalRooms.rooms.map((r) => r.id),
      isNot(contains(waitingCreate.id)),
    );
    expect(finalRooms.rooms.map((r) => r.id), [fresh.id]);
  });

  test('whoever starts to play waits for nobody else', () async {
    final server = await openCorsairServer(postgres);
    Future<TestBrowser> register(String name) async =>
        (await registerTestPlayer(
          server,
          email: 'busy-$name@example.com',
          handle: 'Busy$name',
        )).$1;
    final [host, guest, third] = [
      for (final name in ['Host', 'Guest', 'Third']) await register(name),
    ];
    Future<RoomSummaryDto> open(TestBrowser player) async => (await player.call(
      createRoom,
      const CreateRoomRequest(
        title: 'Table',
        visibility: .publicRoom,
        deckId: 'starter-red',
      ),
    )).valueOrNull!;
    Future<ApiResult<RoomSummaryDto>> join(TestBrowser player, String code) =>
        player.call(
          joinRoom,
          JoinRoomRequest(code: code, deckId: 'starter-blue'),
        );

    final forgotten = [await open(host), await open(guest)];
    final room = await open(host);
    await guest.call(
      enqueueMatchmaking,
      const EnqueueMatchmakingRequest(mode: .casual, deckId: 'starter-blue'),
    );
    expect((await join(guest, room.code)).valueOrNull?.matchId, isNotNull);

    for (final RoomSummaryDto(:code) in forgotten) {
      expect(
        (await join(third, code)).errorOrNull?.code,
        ApiErrorCode.conflict,
      );
    }
    // Nobody is matched with the guest, who looked for a match before.
    final alone = await third.call(
      enqueueMatchmaking,
      const EnqueueMatchmakingRequest(mode: .casual, deckId: 'starter-red'),
    );
    expect(alone.valueOrNull?.matchedMatchId, isNull);
    expect(alone.valueOrNull?.inQueue, isTrue);
  });

  test('the ready decks are for everyone, and rooms know their host', () async {
    final server = await openCorsairServer(postgres);
    final (host, _) = await registerTestPlayer(
      server,
      email: 'ready-host@example.com',
      handle: 'ReadyHost',
    );
    final (guest, _) = await registerTestPlayer(
      server,
      email: 'ready-guest@example.com',
      handle: 'ReadyGuest',
    );
    Future<ApiResult<RoomSummaryDto>> open(String deckId) => host.call(
      createRoom,
      CreateRoomRequest(
        title: 'First match',
        visibility: .publicRoom,
        deckId: deckId,
      ),
    );
    expect(
      (await open('starter-unknown')).errorOrNull?.code,
      ApiErrorCode.notFound,
    );
    expect((await open('starter-red')).valueOrNull?.isHost, isTrue);
    Future<bool> isHost(TestBrowser player) async => (await player.call(
      listRooms,
      const EmptyPayload(),
    )).valueOrNull!.rooms.single.isHost;
    expect(await isHost(host), isTrue);
    expect(await isHost(guest), isFalse);
  });
}
