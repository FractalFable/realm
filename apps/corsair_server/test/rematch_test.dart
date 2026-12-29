import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

/// A player at a table, who waits for what the server says.
class _Seat(final WebSocket _socket) {
  late final StreamIterator<String> _messages = StreamIterator(
    _socket.cast<String>(),
  );

  void send(MatchClientMessage message) =>
      _socket.add(jsonEncode(message.toJson()));

  Future<T> next<T extends MatchServerMessage>([
    bool Function(T message)? test,
  ]) async {
    while (await _messages.moveNext().timeout(const Duration(seconds: 5))) {
      final message = MatchServerMessage.fromJson(
        jsonDecode(_messages.current) as Map<String, Object?>,
      );
      if (message is T && (test == null || test(message))) {
        return message;
      }
    }
    fail('The connection closed before a $T.');
  }

  Future<void> leave() => _socket.close();
}

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late RunningCorsairServer server;
  late TestBrowser red;
  late TestBrowser blue;
  late SavedDeckDto redDeck;
  late SavedDeckDto blueDeck;

  Future<_Seat> sit(TestBrowser player, String matchId) async {
    final seat = _Seat(await player.connectMatch(matchId));
    addTearDown(seat.leave);
    return seat;
  }

  Future<String> pair(QueueMode mode) async {
    await red.call(
      enqueueMatchmaking,
      EnqueueMatchmakingRequest(mode: mode, deckId: redDeck.id),
    );
    final paired = await blue.call(
      enqueueMatchmaking,
      EnqueueMatchmakingRequest(mode: mode, deckId: blueDeck.id),
    );
    return paired.valueOrNull!.matchedMatchId!;
  }

  setUp(() async {
    server = await openCorsairServer(postgres);
    (red, _) = await registerTestPlayer(
      server,
      email: 'red@example.com',
      handle: 'RedCaptain',
    );
    (blue, _) = await registerTestPlayer(
      server,
      email: 'blue@example.com',
      handle: 'BlueCaptain',
    );
    redDeck = await saveStarterDeck(red);
    blueDeck = await saveStarterDeck(blue, color: .blue);
  });

  /// A match that the first player has just given up, and who sits there.
  Future<(String, _Seat, _Seat)> lostMatch({QueueMode mode = .casual}) async {
    final matchId = await pair(mode);
    final first = await sit(red, matchId);
    final second = await sit(blue, matchId);
    await first.next<MatchSnapshotMessage>();
    first.send(
      const SubmitMatchActionMessage(
        expectedSequence: 0,
        action: ConcedeAction(),
      ),
    );
    return (matchId, first, second);
  }

  group('giving up from outside the table', () {
    Future<ApiResult<EmptyPayload>> giveUp(TestBrowser player, String id) =>
        player.call(giveUpMatch, GiveUpMatchRequest(matchId: id));
    Future<ActiveMatchSummaryDto?> activeOf(TestBrowser player) async =>
        (await player.call(
          getMyActiveMatch,
          const EmptyPayload(),
        )).valueOrNull!.match;

    test('ends the match for the one who still sits there', () async {
      final matchId = await pair(.casual);
      final second = await sit(blue, matchId);
      await second.next<MatchSnapshotMessage>();
      expect((await giveUp(red, matchId)).isOk, isTrue);
      final end = await second.next<MatchSnapshotMessage>(
        (message) => message.state.isGameOver,
      );
      expect(end.state.endReason, EndReason.concede);
      expect(end.state.winner, PlayerSeat.p2);
      expect(await activeOf(red), isNull);
      expect(await activeOf(blue), isNull);
      // Once more changes nothing.
      expect((await giveUp(red, matchId)).isOk, isTrue);
      expect((await giveUp(blue, matchId)).isOk, isTrue);
      final replays = await red.call(listReplays, const EmptyPayload());
      expect(replays.valueOrNull!.replays.single.endReason, EndReason.concede);
    });

    test('works when nobody is at the table', () async {
      final matchId = await pair(.casual);
      expect((await giveUp(blue, matchId)).isOk, isTrue);
      expect(await activeOf(red), isNull);
    });

    test('is no error for a match that the server closed', () async {
      final matchId = await pair(.casual);
      final repository = server.database.matchRepository;
      await repository.abandonMatch(matchId, endedAt: DateTime.now());
      expect((await giveUp(red, matchId)).isOk, isTrue);
      expect(await repository.loadActions(matchId), isEmpty);
      expect((await repository.findById(matchId))?.winnerSeat, isNull);
    });

    test('is only for the two who play', () async {
      final matchId = await pair(.casual);
      final (other, _) = await registerTestPlayer(
        server,
        email: 'other@example.com',
        handle: 'Bystander',
      );
      for (final (player, id) in [
        (other, matchId),
        (red, '00000000-0000-0000-0000-000000000000'),
        (red, 'nonsense'),
      ]) {
        expect(
          (await giveUp(player, id)).errorOrNull?.code,
          ApiErrorCode.notFound,
        );
      }
      final anyone = await giveUp(server.openBrowser(), matchId);
      expect(anyone.errorOrNull?.code, ApiErrorCode.unauthorized);
      expect((await activeOf(red))?.matchId, matchId);
    });

    test('a room does not stay when only its match got to know', () async {
      final room = (await red.call(
        createRoom,
        CreateRoomRequest(
          title: 'Friday',
          visibility: .privateRoom,
          deckId: redDeck.id,
        ),
      )).valueOrNull!;
      final joined = (await blue.call(
        joinRoom,
        JoinRoomRequest(code: room.code, deckId: blueDeck.id),
      )).valueOrNull!;
      Future<List<String>> rooms() async => [
        for (final room in (await red.call(
          listRooms,
          const EmptyPayload(),
        )).valueOrNull!.rooms)
          room.id,
      ];
      expect(await rooms(), [room.id]);
      // As if the server had stopped right after.
      await server.database.matchRepository.finishMatch(
        matchId: joined.matchId!,
        winnerSeat: .p1,
        endReason: .concede,
        endedAt: DateTime.now(),
      );
      expect(await rooms(), isEmpty);
    });
  });

  test('there is none with a player who was removed meanwhile', () async {
    final (_, first, second) = await lostMatch();
    await second.next<MatchRematchMessage>();
    second.send(const AskForRematchMessage());
    await first.next<MatchRematchMessage>((m) => m.opponentAsked);
    await server.database.access.remove('BlueCaptain');
    first.send(const AskForRematchMessage());
    final answer = await first.next<MatchRematchMessage>(
      (m) => m.problem != null,
    );
    expect(answer.problem, contains('cannot play on this server'));
    final active = await red.call(getMyActiveMatch, const EmptyPayload());
    expect(active.valueOrNull?.match, isNull);
  });

  test('a request from just before the removal starts nothing', () async {
    // These have passed the check of the session already.
    final account = (await blue.call(
      getSession,
      const EmptyPayload(),
    )).valueOrNull!;
    final room = (await red.call(
      createRoom,
      CreateRoomRequest(
        title: 'Red',
        visibility: .publicRoom,
        deckId: redDeck.id,
      ),
    )).valueOrNull!;
    await server.database.access.remove('BlueCaptain');
    final results = [
      await server.database.rooms.createRoom(
        accountId: account.accountId,
        email: account.email,
        request: CreateRoomRequest(
          title: 'Late',
          visibility: .publicRoom,
          deckId: blueDeck.id,
        ),
      ),
      await server.database.rooms.joinRoom(
        accountId: account.accountId,
        email: account.email,
        request: JoinRoomRequest(code: room.code, deckId: blueDeck.id),
      ),
      await server.database.matchmaking.enqueue(
        accountId: account.accountId,
        email: account.email,
        request: EnqueueMatchmakingRequest(mode: .casual, deckId: blueDeck.id),
      ),
    ];
    for (final result in results) {
      expect(result.errorOrNull?.code, ApiErrorCode.forbidden);
    }
    final rooms = await red.call(listRooms, const EmptyPayload());
    expect(rooms.valueOrNull?.rooms.map((r) => r.status), [RoomStatus.waiting]);
  });

  test(
    'starts once both have asked, with the same decks and no rating',
    () async {
      final (matchId, first, second) = await lostMatch(mode: .ranked);
      const open = MatchRematchMessage(
        asked: false,
        opponentAsked: false,
        opponentHere: true,
        wasRated: true,
      );
      expect(await first.next<MatchRematchMessage>(), open);
      expect(await second.next<MatchRematchMessage>(), open);

      // Asking twice is not the answer of the other one.
      first
        ..send(const AskForRematchMessage())
        ..send(const AskForRematchMessage());
      for (var i = 0; i < 2; i++) {
        final own = await first.next<MatchRematchMessage>();
        expect((own.asked, own.opponentAsked), (true, false));
        expect(own.nextMatchId, isNull);
        final other = await second.next<MatchRematchMessage>();
        expect((other.asked, other.opponentAsked), (false, true));
      }

      second
        ..send(const AskForRematchMessage())
        ..send(const AskForRematchMessage());
      bool started(MatchRematchMessage message) => message.nextMatchId != null;
      final next = (await first.next(started)).nextMatchId!;
      expect((await second.next(started)).nextMatchId, next);
      expect(next, isNot(matchId));

      final before = (await server.database.matchRepository.findById(matchId))!;
      final row = (await server.database.matchRepository.findById(next))!;
      expect(row.mode, 'room');
      expect(row.p1AccountId, before.p1AccountId);
      expect(row.p2AccountId, before.p2AccountId);
      expect(row.p1Deck.toJson(), before.p1Deck.toJson());
      expect(row.p2Deck.toJson(), before.p2Deck.toJson());
      expect(row.allowSpectators, before.allowSpectators);
      expect(row.seed, isNot(before.seed));
      expect(await server.database.matchRepository.listActiveIds(), [next]);

      // Whoever lost the connection just then finds it from the old match.
      await first.leave();
      await second.leave();
      final back = await sit(red, matchId);
      expect((await back.next<MatchRematchMessage>()).nextMatchId, next);
      final table = await sit(red, next);
      expect(
        (await table.next<MatchSnapshotMessage>()).state.isGameOver,
        isFalse,
      );
    },
  );

  test('is not possible before the end, or for who only watches', () async {
    final matchId = await pair(.casual);
    final first = await sit(red, matchId);
    final second = await sit(blue, matchId);
    for (final seat in [first, second]) {
      seat
        ..send(const AskForRematchMessage())
        ..send(const PingMatchMessage());
      await seat.next<MatchPongMessage>();
    }
    expect(await server.database.matchRepository.listActiveIds(), [matchId]);

    final (watcher, _) = await registerTestPlayer(
      server,
      email: 'watcher@example.com',
      handle: 'Watcher',
    );
    final third = await sit(watcher, matchId);
    first.send(
      const SubmitMatchActionMessage(
        expectedSequence: 0,
        action: ConcedeAction(),
      ),
    );
    // What was asked during the match does not count.
    final open = await second.next<MatchRematchMessage>();
    expect((open.asked, open.opponentAsked), (false, false));

    third
      ..send(const AskForRematchMessage())
      ..send(const PingMatchMessage());
    second.send(const AskForRematchMessage());
    expect((await second.next<MatchRematchMessage>()).nextMatchId, isNull);
    final heard = await third.next<MatchServerMessage>(
      (message) =>
          message is MatchPongMessage || message is MatchRematchMessage,
    );
    expect(heard, isA<MatchPongMessage>());
  });

  test('forgets who asked when they leave', () async {
    final (matchId, first, second) = await lostMatch();
    first.send(const AskForRematchMessage());
    await second.next<MatchRematchMessage>((m) => m.opponentAsked);
    await first.leave();
    final gone = await second.next<MatchRematchMessage>((m) => !m.opponentHere);
    expect(gone.opponentAsked, isFalse);
    second.send(const AskForRematchMessage());
    expect(
      (await second.next<MatchRematchMessage>((m) => m.asked)).nextMatchId,
      isNull,
    );

    // They come back, and have to ask again.
    final back = await sit(red, matchId);
    final seen = await back.next<MatchRematchMessage>();
    expect((seen.asked, seen.opponentAsked), (false, true));
    back.send(const AskForRematchMessage());
    await second.next<MatchRematchMessage>((m) => m.nextMatchId != null);
  });

  test('says so if one of them is in another match', () async {
    final (_, first, second) = await lostMatch();
    final (green, _) = await registerTestPlayer(
      server,
      email: 'green@example.com',
      handle: 'GreenCaptain',
    );
    final greenDeck = await saveStarterDeck(green, color: .green);
    await green.call(
      enqueueMatchmaking,
      EnqueueMatchmakingRequest(mode: .casual, deckId: greenDeck.id),
    );
    final other = (await red.call(
      enqueueMatchmaking,
      EnqueueMatchmakingRequest(mode: .casual, deckId: redDeck.id),
    )).valueOrNull!.matchedMatchId!;

    first.send(const AskForRematchMessage());
    second.send(const AskForRematchMessage());
    for (final seat in [first, second]) {
      final refused = await seat.next<MatchRematchMessage>(
        (m) => m.problem != null,
      );
      expect(refused.problem, 'One of you is in another match already.');
      expect((refused.asked, refused.nextMatchId), (false, null));
    }
    expect(await server.database.matchRepository.listActiveIds(), [other]);
  });
}
