import 'dart:async';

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
    bool isHost = false,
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
    isHost: isHost,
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
        expect(created!.isHost, isTrue);
        final left = await cubit.leaveRoom(created.id);
        expect(left, isTrue);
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

    group('who is online', () {
      const ana = OnlinePlayerDto(
        accountId: 'a',
        handle: 'Ana',
        place: .lobby,
        isYou: true,
      );
      const ben = OnlinePlayerDto(
        accountId: 'b',
        handle: 'Ben',
        place: .voyage,
      );
      Future<LobbyCubit> open(FakeLobbyRepository repo) async {
        final cubit = LobbyCubit(repo);
        addTearDown(cubit.close);
        await cubit.load();
        return cubit;
      }

      List<OnlinePlayerDto> shown(LobbyCubit cubit) =>
          (cubit.state as LobbyReady).onlinePlayers;

      test('follows those who come, and start or end a match', () async {
        repo.onlinePlayers = const [ana];
        final cubit = await open(repo);
        expect(shown(cubit), [ana]);
        repo
          ..onlinePlayers = const [ana, ben]
          ..emitLiveEvent(CorsairLiveEvents.playersChanged);
        await pumpEventQueue();
        expect(shown(cubit), [ana, ben]);
        repo
          ..onlinePlayers = const [ana]
          ..emitLiveEvent(CorsairLiveEvents.roomsChanged);
        await pumpEventQueue();
        expect(shown(cubit), [ana]);
      });

      test('is not known without a connection, and comes back', () async {
        repo.onlinePlayers = const [ana, ben];
        final cubit = await open(repo);
        repo.emitSignal(const LiveLost());
        await pumpEventQueue();
        expect(shown(cubit), isEmpty);
        repo.emitSignal(const LiveConnected());
        await pumpEventQueue();
        expect(shown(cubit), [ana, ben]);
      });

      test('an old server that does not know it is no error', () async {
        repo.listOnlinePlayersError = ApiError(
          code: .notFound,
          message: 'Nothing here.',
        );
        final cubit = await open(repo);
        expect(shown(cubit), isEmpty);
        expect((cubit.state as LobbyReady).errorMessage, isNull);
      });

      test('an older answer that comes late changes nothing', () async {
        final slow = _HeldPlayersRepository();
        addTearDown(slow.dispose);
        final cubit = LobbyCubit(slow);
        addTearDown(cubit.close);
        unawaited(cubit.load());
        await pumpEventQueue();
        slow.emitLiveEvent(CorsairLiveEvents.playersChanged);
        await pumpEventQueue();
        slow.answers[1].complete(const Ok([ana]));
        await pumpEventQueue();
        slow.answers[0].complete(const Ok([ana, ben]));
        await pumpEventQueue();
        expect(shown(cubit), [ana]);

        // Nor one that was asked for before the connection was lost.
        slow
          ..emitLiveEvent(CorsairLiveEvents.playersChanged)
          ..emitSignal(const LiveLost());
        await pumpEventQueue();
        slow.answers[2].complete(const Ok([ana, ben]));
        await pumpEventQueue();
        expect(shown(cubit), isEmpty);
      });
    });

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
              isHost: true,
            ),
          ])
          ..emitLiveEvent(CorsairLiveEvents.roomsChanged);
        await Future<void>.delayed(Duration.zero);

        final ready = cubit.state as LobbyReady;
        expect(ready.activeMatchId, 'match-hosted-7');
      },
    );

    test('a room from before a reload leads to its match, once', () async {
      RoomSummaryDto room(RoomStatus status, {bool isHost = true}) =>
          RoomSummaryDto(
            id: isHost ? 'mine' : 'other',
            code: 'ABC234',
            title: 'Friday',
            visibility: .publicRoom,
            status: status,
            hostHandle: 'Navigator',
            allowSpectators: true,
            matchId: status == .active ? 'match-$isHost' : null,
            createdAt: DateTime.utc(2026, 12, 29),
            isHost: isHost,
          );
      repo.setRooms([room(.waiting), room(.waiting, isHost: false)]);
      final cubit = LobbyCubit(repo, initialDeckId: 'deck-1');
      addTearDown(cubit.close);
      await cubit.load();
      String? found() => (cubit.state as LobbyReady).activeMatchId;
      Future<void> hear(List<RoomSummaryDto> rooms) {
        repo
          ..setRooms(rooms)
          ..emitLiveEvent(CorsairLiveEvents.roomsChanged);
        return pumpEventQueue();
      }

      await hear([room(.waiting), room(.active, isHost: false)]);
      expect(found(), isNull, reason: 'others play');
      await hear([room(.active)]);
      expect(found(), 'match-true');

      cubit.clearActiveMatch();
      await hear([room(.active)]);
      expect(found(), isNull, reason: 'the player has left it');

      final reloaded = LobbyCubit(repo, initialDeckId: 'deck-1');
      addTearDown(reloaded.close);
      await reloaded.load();
      expect(
        (reloaded.state as LobbyReady).activeMatchId,
        'match-true',
        reason: 'the friend can have joined while the page was loading',
      );
    });

    test('hears of a friend who joins during the first load', () async {
      final slow = _SlowActiveMatchRepository();
      addTearDown(slow.dispose);
      final cubit = LobbyCubit(slow, initialDeckId: 'deck-1');
      addTearDown(cubit.close);
      final loading = cubit.load();
      await pumpEventQueue();
      slow
        ..setRooms([
          sampleRoom(status: .active, matchId: 'match-7', isHost: true),
        ])
        ..emitLiveEvent(CorsairLiveEvents.roomsChanged);
      await pumpEventQueue();
      expect(cubit.state, isA<LobbyLoading>());
      slow.answer.complete();
      await loading;
      expect((cubit.state as LobbyReady).activeMatchId, 'match-7');
    });

    test('the chosen deck stays chosen when it moves to the account', () async {
      final cubit = LobbyCubit(repo, initialDeckId: 'starter-red');
      addTearDown(cubit.close);
      await cubit.load();
      cubit.followDeck(from: 'starter-blue', to: 'other');
      expect((cubit.state as LobbyReady).selectedDeckId, 'starter-red');
      cubit.followDeck(from: 'starter-red', to: 'mine');
      expect((cubit.state as LobbyReady).selectedDeckId, 'mine');
    });

    test('a match from the queue does not open again', () async {
      repo.queueStatus = const MatchmakingStatusDto(
        inQueue: false,
        matchedMatchId: 'm1',
      );
      final cubit = LobbyCubit(repo, initialDeckId: 'deck-1');
      addTearDown(cubit.close);
      await cubit.load();
      expect((cubit.state as LobbyReady).activeMatchId, 'm1');
      cubit.clearActiveMatch();
      await cubit.load();
      repo.emitLiveEvent(CorsairLiveEvents.matchmakingUpdated);
      await pumpEventQueue();
      expect((cubit.state as LobbyReady).activeMatchId, isNull);
    });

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
        final live = await preview.listLiveMatches();
        final ranked = await preview.getLeaderboard(limit: 2);
        final casual = await preview.getLeaderboard(mode: .casual);
        expect(rooms.valueOrNull, hasLength(2));
        expect(replays.valueOrNull, hasLength(1));
        expect(live.valueOrNull, hasLength(1));
        expect(ranked.valueOrNull?.entries, hasLength(2));
        expect(casual.valueOrNull?.entries, hasLength(2));

        final replay = await preview.getReplay(
          replays.valueOrNull!.first.matchId,
        );
        expect(replay.isOk, isTrue);
        expect(replay.valueOrNull!.record.actions, hasLength(2));
      },
    );

    test('loads live matches, active match, and leaderboard and clears active '
        'match on reconnect', () async {
      final liveMatch = LiveMatchSummaryDto(
        matchId: 'match-live-55',
        mode: 'ranked',
        p1Handle: 'Lookout',
        p2Handle: 'Helmsman',
        actionCount: 7,
        startedAt: fixedNow.subtract(const Duration(minutes: 3)),
      );
      final active = ActiveMatchSummaryDto(
        matchId: 'match-active-1',
        seat: .p2,
        mode: 'casual',
        opponentHandle: 'Captain',
        startedAt: fixedNow.subtract(const Duration(minutes: 2)),
      );
      const rankedEntry = LeaderboardEntryDto(
        rank: 1,
        accountId: 'a1',
        handle: 'Captain',
        avatarSeed: 1,
        mmr: 1600,
        wins: 10,
        losses: 2,
      );
      repo
        ..setLiveMatches([liveMatch])
        ..activeMatch = active
        ..setLeaderboard(.ranked, [rankedEntry]);

      final cubit = LobbyCubit(repo, initialDeckId: 'deck-1');
      addTearDown(cubit.close);
      await cubit.load();

      final ready = cubit.state as LobbyReady;
      expect(ready.liveMatches, [liveMatch]);
      expect(ready.activeMatch, active);
      expect(ready.leaderboard, [rankedEntry]);
      expect(ready.leaderboardMode, QueueMode.ranked);
      expect(repo.listLiveMatchesCalls, 1);
      expect(repo.getMyActiveMatchCalls, 1);
      expect(repo.getLeaderboardCalls, 1);

      // roomsChanged refreshes liveMatches.
      repo
        ..setLiveMatches([])
        ..emitLiveEvent(CorsairLiveEvents.roomsChanged);
      await Future<void>.delayed(Duration.zero);
      expect((cubit.state as LobbyReady).liveMatches, isEmpty);
      expect(repo.listLiveMatchesCalls, 2);

      // Reconnect when active match finished clears activeMatch to null.
      repo
        ..activeMatch = null
        ..emitSignal(const LiveConnected());
      await Future<void>.delayed(Duration.zero);
      expect((cubit.state as LobbyReady).activeMatch, isNull);
      expect(repo.getMyActiveMatchCalls, 3);
      expect(repo.getLeaderboardCalls, 2);
    });

    test(
      'secondary endpoint failures degrade gracefully without LobbyFailure',
      () async {
        final err = ApiError(code: .networkError, message: 'Unavailable');
        repo
          ..listLiveMatchesError = err
          ..getMyActiveMatchError = err
          ..getLeaderboardError = err;

        final cubit = LobbyCubit(repo);
        addTearDown(cubit.close);
        await cubit.load();

        final ready = cubit.state as LobbyReady;
        expect(ready.rooms, hasLength(1));
        expect(ready.liveMatches, isEmpty);
        expect(ready.activeMatch, isNull);
        expect(ready.leaderboard, isEmpty);
      },
    );

    test(
      'loadLeaderboard switches mode and ignores stale out-of-order responses',
      () async {
        final slowRepo = _DelayedLeaderboardRepository();
        addTearDown(slowRepo.dispose);
        final cubit = LobbyCubit(slowRepo);
        addTearDown(cubit.close);
        await cubit.load();

        final casualLoad = cubit.loadLeaderboard(.casual);
        final rankedLoad = cubit.loadLeaderboard(.ranked);

        const rankedRow = LeaderboardEntryDto(
          rank: 1,
          accountId: 'r1',
          handle: 'Ace',
          avatarSeed: 1,
          mmr: 1700,
          wins: 15,
          losses: 1,
        );
        const staleCasualRow = LeaderboardEntryDto(
          rank: 1,
          accountId: 'c1',
          handle: 'StalePlayer',
          avatarSeed: 2,
          mmr: 1100,
          wins: 2,
          losses: 2,
        );

        slowRepo.completers[QueueMode.ranked]!.complete(
          Ok(LeaderboardResponse(mode: .ranked, entries: const [rankedRow])),
        );
        await rankedLoad;

        slowRepo.completers[QueueMode.casual]!.complete(
          Ok(
            LeaderboardResponse(mode: .casual, entries: const [staleCasualRow]),
          ),
        );
        await casualLoad;

        final ready = cubit.state as LobbyReady;
        expect(ready.leaderboardMode, QueueMode.ranked);
        expect(ready.leaderboard, [rankedRow]);
        expect(ready.leaderboardLoading, isFalse);
      },
    );

    test(
      'load() preserves concurrent loadLeaderboard and selectDeck changes made '
      'while reload is in flight',
      () async {
        final slowRepo = _DelayedLeaderboardRepository();
        addTearDown(slowRepo.dispose);
        const rankedRow = LeaderboardEntryDto(
          rank: 1,
          accountId: 'r1',
          handle: 'RankedSeed',
          avatarSeed: 1,
          mmr: 1500,
          wins: 5,
          losses: 2,
        );
        const casualRow = LeaderboardEntryDto(
          rank: 1,
          accountId: 'c1',
          handle: 'CasualLead',
          avatarSeed: 2,
          mmr: 1200,
          wins: 4,
          losses: 1,
        );
        slowRepo
          ..setRooms([sampleRoom()])
          ..setLeaderboard(.ranked, [rankedRow]);

        final cubit = LobbyCubit(slowRepo, initialDeckId: 'deck-1');
        addTearDown(cubit.close);
        await cubit.load();

        final reloadRooms = Completer<ApiResult<List<RoomSummaryDto>>>();
        slowRepo.nextListRooms = reloadRooms;
        final reload = cubit.load();

        // Mutate state while reload is in flight.
        cubit.selectDeck('deck-2');
        final casualLoad = cubit.loadLeaderboard(.casual);

        slowRepo.completers[QueueMode.ranked]!.complete(
          Ok(LeaderboardResponse(mode: .ranked, entries: const [rankedRow])),
        );
        reloadRooms.complete(Ok([sampleRoom()]));
        await reload;

        final midFlight = cubit.state as LobbyReady;
        expect(midFlight.selectedDeckId, 'deck-2');
        expect(midFlight.leaderboardMode, QueueMode.casual);
        expect(midFlight.leaderboardLoading, isTrue);
        expect(midFlight.leaderboard, isEmpty);

        slowRepo.completers[QueueMode.casual]!.complete(
          Ok(LeaderboardResponse(mode: .casual, entries: const [casualRow])),
        );
        await casualLoad;

        final done = cubit.state as LobbyReady;
        expect(done.leaderboardMode, QueueMode.casual);
        expect(done.leaderboardLoading, isFalse);
        expect(done.leaderboard, [casualRow]);
      },
    );

    test(
      'loadLeaderboard before initial load() does not change initial mode',
      () async {
        const rankedRow = LeaderboardEntryDto(
          rank: 1,
          accountId: 'r1',
          handle: 'RankedTop',
          avatarSeed: 1,
          mmr: 1650,
          wins: 12,
          losses: 3,
        );
        const casualRow = LeaderboardEntryDto(
          rank: 1,
          accountId: 'c1',
          handle: 'CasualTop',
          avatarSeed: 2,
          mmr: 1250,
          wins: 6,
          losses: 2,
        );
        repo
          ..setLeaderboard(.ranked, [rankedRow])
          ..setLeaderboard(.casual, [casualRow]);

        final cubit = LobbyCubit(repo);
        addTearDown(cubit.close);
        await cubit.loadLeaderboard(.casual);
        expect(cubit.state, isA<LobbyLoading>());
        expect(repo.getLeaderboardCalls, 0);

        await cubit.load();
        final ready = cubit.state as LobbyReady;
        expect(ready.leaderboardMode, QueueMode.ranked);
        expect(ready.leaderboard, [rankedRow]);
      },
    );

    group('the way back into a match', () {
      final match = ActiveMatchSummaryDto(
        matchId: 'match-7',
        seat: .p1,
        mode: 'room',
        opponentHandle: 'Rival',
        startedAt: fixedNow,
      );
      ActiveMatchSummaryDto? shown(LobbyCubit cubit) =>
          (cubit.state as LobbyReady).activeMatch;

      test('is there when asked again, and stays without an answer', () async {
        final cubit = LobbyCubit(repo);
        addTearDown(cubit.close);
        await cubit.refreshActiveMatch();
        expect(repo.getMyActiveMatchCalls, 0);
        await cubit.load();
        expect(shown(cubit), isNull);

        repo.activeMatch = match;
        await cubit.refreshActiveMatch();
        expect(shown(cubit), match);

        repo.getMyActiveMatchError = ApiError(
          code: .networkError,
          message: 'Offline.',
        );
        await cubit.refreshActiveMatch();
        expect(shown(cubit), match);
        expect((cubit.state as LobbyReady).errorMessage, isNull);
      });

      test('comes and goes as matches start and end', () async {
        final cubit = LobbyCubit(repo);
        addTearDown(cubit.close);
        await cubit.load();

        for (final now in [match, null]) {
          repo
            ..activeMatch = now
            ..emitLiveEvent(CorsairLiveEvents.roomsChanged);
          await pumpEventQueue();
          expect(shown(cubit), now);
        }
      });

      for (final (name, start) in <(String, Future<void> Function(LobbyCubit))>[
        ('a room', (c) => c.createRoom(title: 'Duel', visibility: .publicRoom)),
        ('a code', (c) => c.joinByCode('HARBOR')),
        ('the queue', (c) => c.enqueue(.casual)),
      ]) {
        test('shows when the server refuses $name because of it', () async {
          final refused = ApiError(
            code: .conflict,
            message: 'Finish it first.',
          );
          final cubit = LobbyCubit(repo, initialDeckId: 'deck-1');
          addTearDown(cubit.close);
          await cubit.load();
          repo
            ..activeMatch = match
            ..createRoomError = refused
            ..joinRoomError = refused
            ..enqueueError = refused;
          await start(cubit);
          await pumpEventQueue();
          expect(shown(cubit), match);
          expect((cubit.state as LobbyReady).errorMessage, 'Finish it first.');
        });
      }

      test('goes for good when the player gives up', () async {
        final slow = _HeldActiveMatchRepository();
        addTearDown(slow.dispose);
        final cubit = LobbyCubit(slow);
        addTearDown(cubit.close);
        final load = cubit.load();
        slow.answers.removeAt(0).complete(Ok(match));
        await load;

        final asked = cubit.refreshActiveMatch();
        expect(await cubit.giveUpMatch('match-7'), isNull);
        expect(slow.givenUpMatchIds, ['match-7']);
        expect(shown(cubit), isNull);
        // The answer from just before does not bring it back.
        slow.answers.single.complete(Ok(match));
        await asked;
        expect(shown(cubit), isNull);
      });

      test('stays when giving up fails, if the match goes on', () async {
        repo
          ..activeMatch = match
          ..giveUpMatchError = ApiError(
            code: .networkError,
            message: 'Offline.',
          );
        final cubit = LobbyCubit(repo);
        addTearDown(cubit.close);
        await cubit.load();
        expect(await cubit.giveUpMatch('match-7'), 'Offline.');
        expect(shown(cubit), match);

        repo.activeMatch = null;
        expect(await cubit.giveUpMatch('match-7'), isNull);
        expect(shown(cubit), isNull);
      });

      test('does not come back with an older answer', () async {
        final slow = _HeldActiveMatchRepository();
        addTearDown(slow.dispose);
        final cubit = LobbyCubit(slow);
        addTearDown(cubit.close);
        final load = cubit.load();
        slow.answers.removeAt(0).complete(const Ok(null));
        await load;

        final older = cubit.load();
        final newer = cubit.refreshActiveMatch();
        slow.answers[1].complete(const Ok(null));
        await newer;
        slow.answers[0].complete(Ok(match));
        await older;
        expect(shown(cubit), isNull);
      });

      test('comes with an older answer if the newer one is an error', () async {
        final slow = _HeldActiveMatchRepository();
        addTearDown(slow.dispose);
        final cubit = LobbyCubit(slow);
        addTearDown(cubit.close);
        final load = cubit.load();
        slow.answers.removeAt(0).complete(const Ok(null));
        await load;

        final older = cubit.load();
        final newer = cubit.refreshActiveMatch();
        slow.answers[1].complete(
          Err(ApiError(code: .networkError, message: 'Offline.')),
        );
        await newer;
        slow.answers[0].complete(Ok(match));
        await older;
        expect(shown(cubit), match);
      });

      test('a load from before signing in that ends last is dropped', () async {
        final slow = _HeldActiveMatchRepository();
        addTearDown(slow.dispose);
        final cubit = LobbyCubit(slow);
        addTearDown(cubit.close);
        final before = cubit.load();
        slow
          ..setRooms([sampleRoom()])
          ..setReplays([sampleReplaySummary()]);
        final signedIn = cubit.load();
        slow.answers[1].complete(Ok(match));
        await signedIn;
        final ready = cubit.state;
        expect(shown(cubit), match);
        expect((ready as LobbyReady).rooms, hasLength(1));
        expect(ready.replays, hasLength(1));

        slow.answers[0].complete(const Ok(null));
        await before;
        expect(cubit.state, ready);
      });
    });
  });
}

final class _DelayedLeaderboardRepository extends FakeLobbyRepository {
  final Map<QueueMode, Completer<ApiResult<LeaderboardResponse>>> completers =
      {};
  Completer<ApiResult<List<RoomSummaryDto>>>? nextListRooms;
  bool _initialDone = false;

  @override
  Future<ApiResult<List<RoomSummaryDto>>> listRooms() {
    final completer = nextListRooms;
    if (completer != null) {
      nextListRooms = null;
      return completer.future;
    }
    return super.listRooms();
  }

  @override
  Future<ApiResult<LeaderboardResponse>> getLeaderboard({
    QueueMode mode = .ranked,
    int limit = 25,
  }) {
    if (!_initialDone) {
      _initialDone = true;
      return super.getLeaderboard(mode: mode, limit: limit);
    }
    final completer = Completer<ApiResult<LeaderboardResponse>>();
    completers[mode] = completer;
    return completer.future;
  }
}

/// Answers last which match the player is in.
final class _SlowActiveMatchRepository extends FakeLobbyRepository {
  final Completer<void> answer = Completer();

  @override
  Future<ApiResult<ActiveMatchSummaryDto?>> getMyActiveMatch() async {
    await answer.future;
    return await super.getMyActiveMatch();
  }
}

/// Each question about the player's match waits for an answer of its own.
final class _HeldActiveMatchRepository extends FakeLobbyRepository {
  final List<Completer<ApiResult<ActiveMatchSummaryDto?>>> answers = [];

  @override
  Future<ApiResult<ActiveMatchSummaryDto?>> getMyActiveMatch() {
    final answer = Completer<ApiResult<ActiveMatchSummaryDto?>>();
    answers.add(answer);
    return answer.future;
  }
}

/// Answers who is online only when the test says so.
final class _HeldPlayersRepository extends FakeLobbyRepository {
  final List<Completer<ApiResult<List<OnlinePlayerDto>>>> answers = [];

  @override
  Future<ApiResult<List<OnlinePlayerDto>>> listOnlinePlayers() {
    final answer = Completer<ApiResult<List<OnlinePlayerDto>>>();
    answers.add(answer);
    return answer.future;
  }
}
