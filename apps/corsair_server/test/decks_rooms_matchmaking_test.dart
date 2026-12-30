import 'dart:async';
import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test(
    'deck CRUD validates legality server-side and blocks cross-user access',
    () async {
      final server = await openCorsairServer(postgres);
      final (alice, _) = await registerTestPlayer(
        server,
        email: 'alice@example.com',
        handle: 'AliceCorsair',
      );
      final (bob, _) = await registerTestPlayer(
        server,
        email: 'bob@example.com',
        handle: 'BobCorsair',
      );

      // Save a valid starter deck.
      final red = buildStarterDeck(.red);
      final createdRes = await alice.call(
        saveDeck,
        SaveDeckRequest(
          name: 'Alice Red',
          leaderId: red.leaderId,
          mainDeck: red.mainDeck,
        ),
      );
      expect(createdRes.isOk, isTrue);
      final created = createdRes.valueOrNull!;
      expect(created.isValid, isTrue);

      // Save an incomplete deck -> stored with isValid == false.
      final draftRes = await alice.call(
        saveDeck,
        SaveDeckRequest(
          name: 'Incomplete Draft',
          leaderId: red.leaderId,
          mainDeck: const [DeckEntry(cardId: 'EX01-002', count: 4)],
        ),
      );
      expect(draftRes.isOk, isTrue);
      expect(draftRes.valueOrNull?.isValid, isFalse);

      // Cross-user update and delete are forbidden.
      final bobUpdate = await bob.call(
        saveDeck,
        SaveDeckRequest(
          id: created.id,
          name: 'Hijacked',
          leaderId: red.leaderId,
          mainDeck: red.mainDeck,
        ),
      );
      expect(bobUpdate.errorOrNull?.code, ApiErrorCode.forbidden);

      final bobDelete = await bob.call(
        deleteDeck,
        DeleteDeckRequest(id: created.id),
      );
      expect(bobDelete.errorOrNull?.code, ApiErrorCode.forbidden);

      // Owner can update and delete their own deck.
      final renamed = await alice.call(
        saveDeck,
        SaveDeckRequest(
          id: created.id,
          name: 'Alice Red v2',
          leaderId: red.leaderId,
          mainDeck: red.mainDeck,
        ),
      );
      expect(renamed.isOk, isTrue);
      expect(renamed.valueOrNull?.name, 'Alice Red v2');

      final listed = await alice.call(listDecks, const EmptyPayload());
      expect(listed.valueOrNull?.decks, hasLength(2));

      final deleted = await alice.call(
        deleteDeck,
        DeleteDeckRequest(id: created.id),
      );
      expect(deleted.isOk, isTrue);

      final afterDelete = await alice.call(listDecks, const EmptyPayload());
      expect(afterDelete.valueOrNull?.decks, hasLength(1));
    },
  );

  test('room create, live notification, join-by-code, and matchmaking pair players', () async {
    final server = await openCorsairServer(postgres);
    final (alice, _) = await registerTestPlayer(
      server,
      email: 'host@example.com',
      handle: 'HostAlice',
    );
    final (bob, _) = await registerTestPlayer(
      server,
      email: 'guest@example.com',
      handle: 'GuestBob',
    );

    final aliceDeck = await saveStarterDeck(alice);
    final bobDeck = await saveStarterDeck(bob, color: .blue);

    // Connect Alice to `/api/v1/ws` to confirm live events are broadcast.
    final liveWs = await alice.connectLive();
    addTearDown(liveWs.close);
    final liveEvents = StreamIterator<String>(
      liveWs.map(
        (raw) => LiveEvent.fromJson(
          jsonDecode(raw as String) as Map<String, Object?>,
        ).type,
      ),
    );
    expect(await liveEvents.moveNext(), isTrue);
    expect(liveEvents.current, LiveEvent.heartbeat);
    // She is online herself, which comes a moment later.
    expect(await liveEvents.moveNext(), isTrue);
    expect(liveEvents.current, CorsairLiveEvents.playersChanged);

    // Create a public room.
    final roomRes = await alice.call(
      createRoom,
      CreateRoomRequest(
        title: 'Sunset Table',
        visibility: .publicRoom,
        deckId: aliceDeck.id,
      ),
    );
    expect(roomRes.isOk, isTrue);
    final room = roomRes.valueOrNull!;
    expect(room.code, hasLength(6));
    expect(room.status, RoomStatus.waiting);
    expect(room.hostHandle, 'HostAlice');

    expect(await liveEvents.moveNext(), isTrue);
    expect(liveEvents.current, CorsairLiveEvents.roomsChanged);
    expect(await liveEvents.moveNext(), isTrue);
    expect(liveEvents.current, CorsairLiveEvents.matchmakingUpdated);

    // Bob sees the public room and joins by code -> authoritative match created.
    final listed = await bob.call(listRooms, const EmptyPayload());
    expect(listed.valueOrNull?.rooms.map((r) => r.id), contains(room.id));

    final joinedRes = await bob.call(
      joinRoom,
      JoinRoomRequest(code: room.code.toLowerCase(), deckId: bobDeck.id),
    );
    expect(joinedRes.isOk, isTrue);
    final joined = joinedRes.valueOrNull!;
    expect(joined.status, RoomStatus.active);
    expect(joined.guestHandle, 'GuestBob');
    expect(joined.matchId, isNotNull);

    expect(await liveEvents.moveNext(), isTrue);
    expect(liveEvents.current, CorsairLiveEvents.roomsChanged);
    expect(await liveEvents.moveNext(), isTrue);
    expect(liveEvents.current, CorsairLiveEvents.matchmakingUpdated);

    // Finish the room match so Alice and Bob can enter Ranked matchmaking.
    await server.database.matches.forfeitDisconnected(joined.matchId!, .p2);

    // Matchmaking pairs Alice and Bob in Ranked mode immediately.
    final q1 = await alice.call(
      enqueueMatchmaking,
      EnqueueMatchmakingRequest(mode: .ranked, deckId: aliceDeck.id),
    );
    expect(q1.isOk, isTrue);
    expect(q1.valueOrNull?.inQueue, isTrue);
    expect(q1.valueOrNull?.matchedMatchId, isNull);

    final q2 = await bob.call(
      enqueueMatchmaking,
      EnqueueMatchmakingRequest(mode: .ranked, deckId: bobDeck.id),
    );
    expect(q2.isOk, isTrue);
    expect(q2.valueOrNull?.inQueue, isFalse);
    final pairedMatchId = q2.valueOrNull?.matchedMatchId;
    expect(pairedMatchId, isNotNull);

    final aliceStatus = await alice.call(
      getMatchmakingStatus,
      const EmptyPayload(),
    );
    expect(aliceStatus.valueOrNull?.matchedMatchId, pairedMatchId);

    // Cancel clears the ticket.
    final cancelled = await alice.call(cancelMatchmaking, const EmptyPayload());
    expect(cancelled.valueOrNull?.inQueue, isFalse);
    expect(cancelled.valueOrNull?.matchedMatchId, isNull);
  });

  test(
    'matches that start at once do not block each other or share a player',
    () async {
      final server = await openCorsairServer(postgres);
      final players = [
        for (final name in ['Ada', 'Ben', 'Cleo'])
          (await registerTestPlayer(
            server,
            email: '$name@example.com',
            handle: name,
          )).$1,
      ];
      final [ada, ben, cleo] = players;

      Future<String> host(TestBrowser player) async => (await player.call(
        createRoom,
        const CreateRoomRequest(
          title: 'Table',
          visibility: .privateRoom,
          deckId: 'starter-red',
        ),
      )).valueOrNull!.code;
      Future<ApiResult<Object>> join(TestBrowser player, String code) => player
          .call(joinRoom, JoinRoomRequest(code: code, deckId: 'starter-blue'));
      Future<ApiResult<Object>> queue(TestBrowser player) => player.call(
        enqueueMatchmaking,
        const EnqueueMatchmakingRequest(mode: .casual, deckId: 'starter-blue'),
      );

      // Each round is a race, so one that goes well by chance proves little.
      for (var round = 0; round < 8; round++) {
        final (adas, bens) = (await host(ada), await host(ben));
        if (round.isOdd) {
          await queue(cleo);
        }
        final results = await Future.wait([
          join(ada, bens),
          join(ben, adas),
          if (round.isOdd) queue(ada) else join(cleo, adas),
        ]);
        for (final result in results) {
          expect(
            result.errorOrNull?.code,
            anyOf(isNull, ApiErrorCode.conflict, ApiErrorCode.notFound),
          );
        }

        final active = await server.database.matchRepository.listActiveIds();
        expect(active, hasLength(1), reason: 'round $round');
        await server.database.matches.forfeitDisconnected(active.single, .p2);
        await cleo.call(cancelMatchmaking, const EmptyPayload());
        for (final player in players) {
          final open = (await player.call(
            listRooms,
            const EmptyPayload(),
          )).valueOrNull!.rooms;
          for (final room in open.where(
            (r) => r.isHost && r.status == .waiting,
          )) {
            await player.call(leaveRoom, LeaveRoomRequest(roomId: room.id));
          }
        }
      }
    },
  );
}
