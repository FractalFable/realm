import 'package:bloc_test/bloc_test.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

void main() {
  final fixedNow = DateTime.utc(2026, 6, 1, 12);

  RoomSummaryDto sampleRoom({
    String id = 'room-1',
    String code = 'HARBOR',
    String title = 'Open Sea Skirmish',
    RoomVisibility visibility = .publicRoom,
    RoomStatus status = .waiting,
    String hostHandle = 'FirstMate',
    String? guestHandle,
    bool allowSpectators = true,
    String? matchId,
  }) => RoomSummaryDto(
    id: id,
    code: code,
    title: title,
    visibility: visibility,
    status: status,
    hostHandle: hostHandle,
    guestHandle: guestHandle,
    allowSpectators: allowSpectators,
    matchId: matchId,
    createdAt: fixedNow,
  );

  ReplaySummaryDto sampleReplaySummary({String matchId = 'match-99'}) =>
      ReplaySummaryDto(
        matchId: matchId,
        p1Handle: 'Captain',
        p2Handle: 'Quartermaster',
        winnerSeat: .p1,
        endReason: .zeroLifeDamage,
        actionCount: 14,
        startedAt: fixedNow.subtract(const Duration(minutes: 20)),
        endedAt: fixedNow.subtract(const Duration(minutes: 5)),
      );

  MatchReplayResponse sampleReplayResponse({String matchId = 'match-99'}) =>
      MatchReplayResponse(
        summary: sampleReplaySummary(matchId: matchId),
        record: ReplayRecord(
          matchId: matchId,
          packVersion: starterPackVersion,
          seed: 77,
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          actions: const [
            ReplayActionEntry(
              seq: 1,
              actor: .p1,
              action: ChooseTurnOrderAction(goFirst: true),
            ),
            ReplayActionEntry(seq: 2, actor: .p2, action: ConcedeAction()),
          ],
        ),
      );

  group('LobbyCubit', () {
    late FakeLobbyRepository repo;

    setUp(() {
      final replay = sampleReplayResponse();
      repo = FakeLobbyRepository(
        rooms: [sampleRoom()],
        replays: [replay.summary],
        replayPayloads: {replay.summary.matchId: replay},
        clock: () => fixedNow,
      );
    });

    tearDown(() async {
      await repo.dispose();
    });

    blocTest<LobbyCubit, LobbyState>(
      'loads rooms, queue status, and replays and subscribes to live signals',
      build: () => LobbyCubit(repo, initialDeckId: 'deck-1'),
      act: (cubit) async {
        await cubit.load();
        expect(repo.hasLiveListener, isTrue);
      },
      expect: () => [
        LobbyReady(
          rooms: [sampleRoom()],
          queueStatus: const MatchmakingStatusDto(inQueue: false),
          replays: [sampleReplaySummary()],
          selectedDeckId: 'deck-1',
        ),
      ],
      verify: (_) {
        expect(repo.hasLiveListener, isFalse);
        expect(repo.listRoomsCalls, 1);
        expect(repo.getQueueStatusCalls, 1);
        expect(repo.listReplaysCalls, 1);
      },
    );

    test('cancels liveSignals subscription in close()', () async {
      final cubit = LobbyCubit(repo);
      await cubit.load();
      expect(repo.hasLiveListener, isTrue);

      await cubit.close();
      expect(repo.hasLiveListener, isFalse);
    });

    blocTest<LobbyCubit, LobbyState>(
      'emits LobbyFailure when initial load fails',
      build: () {
        repo.listRoomsError = ApiError(
          code: .networkError,
          message: 'Server unreachable.',
        );
        return LobbyCubit(repo);
      },
      act: (cubit) => cubit.load(),
      expect: () => [const LobbyFailure('Server unreachable.')],
    );

    blocTest<LobbyCubit, LobbyState>(
      'selectDeck updates selectedDeckId',
      build: () => LobbyCubit(repo),
      act: (cubit) async {
        await cubit.load();
        cubit.selectDeck('deck-blue');
      },
      expect: () => [
        LobbyReady(
          rooms: [sampleRoom()],
          queueStatus: const MatchmakingStatusDto(inQueue: false),
          replays: [sampleReplaySummary()],
        ),
        LobbyReady(
          rooms: [sampleRoom()],
          queueStatus: const MatchmakingStatusDto(inQueue: false),
          replays: [sampleReplaySummary()],
          selectedDeckId: 'deck-blue',
        ),
      ],
    );

    blocTest<LobbyCubit, LobbyState>(
      'creates a room and leaves it cleanly',
      build: () => LobbyCubit(repo, initialDeckId: 'deck-1'),
      act: (cubit) async {
        await cubit.load();
        final created = await cubit.createRoom(
          title: 'Private Duel',
          visibility: .privateRoom,
          allowSpectators: false,
        );
        expect(created, isNotNull);
        expect(cubit.hostedRoomId, created!.id);
        final left = await cubit.leaveRoom(created.id);
        expect(left, isTrue);
        expect(cubit.hostedRoomId, isNull);
      },
      expect: () {
        final created = RoomSummaryDto(
          id: 'room-1',
          code: 'CR0001',
          title: 'Private Duel',
          visibility: .privateRoom,
          status: .waiting,
          hostHandle: 'Navigator',
          allowSpectators: false,
          createdAt: fixedNow,
        );
        // Note: initial sampleRoom also had id 'room-1' so let's verify
        // via verify/states if IDs match, or use a distinct initial room ID.
        return [
          isA<LobbyReady>().having((s) => s.rooms, 'initial', hasLength(1)),
          isA<LobbyReady>().having((s) => s.busy, 'busy creating', isTrue),
          isA<LobbyReady>()
              .having((s) => s.busy, 'done creating', isFalse)
              .having(
                (s) => s.rooms.any((r) => r.title == created.title),
                'contains created',
                isTrue,
              ),
          isA<LobbyReady>().having((s) => s.busy, 'busy leaving', isTrue),
          isA<LobbyReady>()
              .having((s) => s.busy, 'done leaving', isFalse)
              .having(
                (s) => s.rooms.any((r) => r.title == created.title),
                'removed created',
                isFalse,
              ),
        ];
      },
    );

    blocTest<LobbyCubit, LobbyState>(
      'joinByCode normalizes code and sets activeMatchId',
      build: () => LobbyCubit(repo, initialDeckId: 'deck-1'),
      act: (cubit) async {
        await cubit.load();
        await cubit.joinByCode('  harbor  ');
      },
      expect: () => [
        isA<LobbyReady>().having((s) => s.activeMatchId, 'initial', isNull),
        isA<LobbyReady>().having((s) => s.busy, 'busy', isTrue),
        isA<LobbyReady>()
            .having((s) => s.busy, 'idle', isFalse)
            .having((s) => s.activeMatchId, 'matched', 'match-room-1')
            .having((s) => s.rooms.first.status, 'active', RoomStatus.active),
      ],
    );

    blocTest<LobbyCubit, LobbyState>(
      'joinByCode reports error when room code does not exist',
      build: () => LobbyCubit(repo, initialDeckId: 'deck-1'),
      act: (cubit) async {
        await cubit.load();
        final joined = await cubit.joinByCode('ZZZZZZ');
        expect(joined, isNull);
      },
      expect: () => [
        isA<LobbyReady>(),
        isA<LobbyReady>().having((s) => s.busy, 'busy', isTrue),
        isA<LobbyReady>()
            .having((s) => s.busy, 'idle', isFalse)
            .having(
              (s) => s.errorMessage,
              'error',
              contains('No waiting room found'),
            ),
      ],
    );

    blocTest<LobbyCubit, LobbyState>(
      'enqueue and cancelQueue update queueStatus',
      build: () => LobbyCubit(repo, initialDeckId: 'deck-1'),
      act: (cubit) async {
        await cubit.load();
        await cubit.enqueue(.ranked);
        await cubit.cancelQueue();
      },
      expect: () => [
        isA<LobbyReady>().having((s) => s.queueStatus.inQueue, 'idle', isFalse),
        isA<LobbyReady>().having((s) => s.busy, 'enqueueing', isTrue),
        isA<LobbyReady>()
            .having((s) => s.busy, 'queued', isFalse)
            .having((s) => s.queueStatus.inQueue, 'inQueue', isTrue)
            .having((s) => s.queueStatus.mode, 'mode', QueueMode.ranked),
        isA<LobbyReady>().having((s) => s.busy, 'cancelling', isTrue),
        isA<LobbyReady>()
            .having((s) => s.busy, 'cancelled', isFalse)
            .having((s) => s.queueStatus.inQueue, 'not inQueue', isFalse),
      ],
    );

    blocTest<LobbyCubit, LobbyState>(
      'enqueue sets activeMatchId immediately when server matches right away',
      build: () {
        repo.autoMatchOnEnqueue = true;
        return LobbyCubit(repo, initialDeckId: 'deck-1');
      },
      act: (cubit) async {
        await cubit.load();
        await cubit.enqueue(.casual);
        cubit.clearActiveMatch();
      },
      expect: () => [
        isA<LobbyReady>(),
        isA<LobbyReady>().having((s) => s.busy, 'busy', isTrue),
        isA<LobbyReady>()
            .having((s) => s.busy, 'idle', isFalse)
            .having((s) => s.activeMatchId, 'matched', 'match-queue-1'),
        isA<LobbyReady>().having((s) => s.activeMatchId, 'cleared', isNull),
      ],
    );

    blocTest<LobbyCubit, LobbyState>(
      'requires a selected deck before enqueueing or creating a room',
      build: () => LobbyCubit(repo),
      act: (cubit) async {
        await cubit.load();
        await cubit.enqueue(.casual);
        cubit.clearError();
        await cubit.createRoom(title: 'Test', visibility: .publicRoom);
      },
      expect: () => [
        isA<LobbyReady>().having((s) => s.errorMessage, 'clean', isNull),
        isA<LobbyReady>().having(
          (s) => s.errorMessage,
          'deck required',
          'Select a valid deck first.',
        ),
        isA<LobbyReady>().having((s) => s.errorMessage, 'cleared', isNull),
        isA<LobbyReady>().having(
          (s) => s.errorMessage,
          'deck required',
          'Select a valid deck first.',
        ),
      ],
    );

    test(
      'liveSignals refetch rooms and matchmaking status and trigger match open',
      () async {
        final cubit = LobbyCubit(repo, initialDeckId: 'deck-1');
        addTearDown(cubit.close);
        await cubit.load();

        // Simulate rooms_changed live hint with a new room.
        final newRoom = sampleRoom(
          id: 'room-2',
          code: 'BREEZE',
          title: 'Evening Tournament',
        );
        repo
          ..setRooms([sampleRoom(), newRoom])
          ..emitLiveEvent(CorsairLiveEvents.roomsChanged);
        await Future<void>.delayed(Duration.zero);

        final afterRooms = cubit.state as LobbyReady;
        expect(afterRooms.rooms, hasLength(2));
        expect(afterRooms.rooms.last.code, 'BREEZE');
        expect(repo.listRoomsCalls, 2);

        // Simulate matchmaking_updated live hint producing a matchedMatchId.
        repo
          ..queueStatus = const MatchmakingStatusDto(
            inQueue: false,
            mode: .ranked,
            matchedMatchId: 'match-live-42',
          )
          ..emitLiveEvent(CorsairLiveEvents.matchmakingUpdated);
        await Future<void>.delayed(Duration.zero);

        final afterMatch = cubit.state as LobbyReady;
        expect(afterMatch.activeMatchId, 'match-live-42');
        expect(repo.getQueueStatusCalls, 2);

        // Simulate LiveConnected reconnect hint refreshing everything.
        repo.emitSignal(const LiveConnected());
        await Future<void>.delayed(Duration.zero);
        expect(repo.listRoomsCalls, 3);
        expect(repo.getQueueStatusCalls, 3);
        expect(repo.listReplaysCalls, 2);
      },
    );

    test(
      'hosted room transitioning to active via roomsChanged sets activeMatchId',
      () async {
        final cubit = LobbyCubit(repo, initialDeckId: 'deck-1');
        addTearDown(cubit.close);
        await cubit.load();

        final created = await cubit.createRoom(
          title: 'My Hosted Room',
          visibility: .publicRoom,
        );
        expect(created, isNotNull);

        repo
          ..setRooms([
            sampleRoom(
              id: created!.id,
              code: created.code,
              title: created.title,
              status: .active,
              hostHandle: created.hostHandle,
              guestHandle: 'Challenger',
              matchId: 'match-hosted-7',
            ),
          ])
          ..emitLiveEvent(CorsairLiveEvents.roomsChanged);
        await Future<void>.delayed(Duration.zero);

        final ready = cubit.state as LobbyReady;
        expect(ready.activeMatchId, 'match-hosted-7');
        expect(cubit.hostedRoomId, isNull);
      },
    );

    test(
      'loadReplay returns payload on success and sets error on miss',
      () async {
        final cubit = LobbyCubit(repo, initialDeckId: 'deck-1');
        addTearDown(cubit.close);
        await cubit.load();

        final loaded = await cubit.loadReplay('match-99');
        expect(loaded, isNotNull);
        expect(loaded!.summary.matchId, 'match-99');
        expect((cubit.state as LobbyReady).errorMessage, isNull);

        final missing = await cubit.loadReplay('does-not-exist');
        expect(missing, isNull);
        expect((cubit.state as LobbyReady).errorMessage, 'Replay not found.');
      },
    );

    test(
      'FakeLobbyRepository.preview builds deterministic sample data',
      () async {
        final preview = FakeLobbyRepository.preview(clock: () => fixedNow);
        addTearDown(preview.dispose);

        final rooms = await preview.listRooms();
        final replays = await preview.listReplays();
        expect(rooms.valueOrNull, hasLength(2));
        expect(replays.valueOrNull, hasLength(1));

        final replay = await preview.getReplay(
          replays.valueOrNull!.first.matchId,
        );
        expect(replay.isOk, isTrue);
        expect(replay.valueOrNull!.record.actions, hasLength(2));
      },
    );
  });
}
