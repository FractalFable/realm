import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

/// Somebody at a table. Keeps what the server says.
class _Seat(final WebSocket _socket) {
  late final StreamIterator<String> _messages = StreamIterator(
    _socket.cast<String>(),
  );

  void send(MatchClientMessage message) =>
      _socket.add(jsonEncode(message.toJson()));

  void ask(int sequence) => send(AskCoachMessage(sequence: sequence));

  /// The next message of type [T]. Those before it are of other types.
  Future<T> next<T extends MatchServerMessage>() async {
    while (await _messages.moveNext().timeout(const Duration(seconds: 10))) {
      final message = MatchServerMessage.fromJson(
        jsonDecode(_messages.current) as Map<String, Object?>,
      );
      if (message is T) return message;
    }
    fail('The connection closed before a $T.');
  }

  /// Everything up to the answer to a ping.
  Future<List<MatchServerMessage>> rest() async {
    send(const PingMatchMessage());
    final all = <MatchServerMessage>[];
    while (true) {
      final message = await next<MatchServerMessage>();
      if (message is MatchPongMessage) return all;
      all.add(message);
    }
  }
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

  Future<_Seat> sit(TestBrowser player, String matchId) async {
    final socket = await player.connectMatch(matchId);
    addTearDown(socket.close);
    return _Seat(socket);
  }

  Future<_Seat> watch(String matchId) async {
    final (browser, _) = await registerTestPlayer(
      server,
      email: 'green@example.com',
      handle: 'GreenGuest',
    );
    return await sit(browser, matchId);
  }

  Future<String> startRoom({bool allowCoach = true}) async {
    final room = (await red.call(
      createRoom,
      CreateRoomRequest(
        title: 'Room',
        visibility: .publicRoom,
        deckId: redDeck.id,
        allowCoach: allowCoach,
      ),
    )).valueOrNull!;
    expect(room.allowCoach, allowCoach);
    final listed = (await blue.call(
      listRooms,
      const EmptyPayload(),
    )).valueOrNull!.rooms.single;
    expect(listed.allowCoach, allowCoach);
    final joined = (await blue.call(
      joinRoom,
      JoinRoomRequest(code: room.code, deckId: blueDeck.id),
    )).valueOrNull!;
    expect(joined.allowCoach, allowCoach);
    return joined.matchId!;
  }

  /// Both players at the table, first the one who has to choose now.
  Future<(_Seat, _Seat, PlayerSeat, int)> sitBoth(String matchId) async {
    final seats = {
      PlayerSeat.p1: await sit(red, matchId),
      PlayerSeat.p2: await sit(blue, matchId),
    };
    for (final seat in seats.values) {
      await seat.rest();
    }
    final state = server.database.matches.cachedMatch(matchId)!.state;
    final now = state.waitsFor!;
    return (seats[now]!, seats[now.opponent]!, now, state.sequence);
  }

  test(
    'only who asks gets the advice, and everybody sees that they did',
    () async {
      final matchId = await startRoom();
      final (asker, other, seat, sequence) = await sitBoth(matchId);
      final watcher = await watch(matchId);
      final first = await watcher.next<MatchSnapshotMessage>();
      expect(first.allowsCoach, isTrue);
      expect(first.coachedSeats, isEmpty);

      asker.ask(sequence);
      expect((await asker.next<MatchSnapshotMessage>()).coachedSeats, {seat});
      final answer = await asker.next<CoachAnswerMessage>();
      expect(answer.sequence, sequence);
      expect(answer.failed, isFalse);
      final idea = answer.advice!.best;

      for (final table in [other, watcher]) {
        final messages = await table.rest();
        expect(messages.whereType<CoachAnswerMessage>(), isEmpty);
        expect(messages.whereType<MatchSnapshotMessage>().single.coachedSeats, {
          seat,
        });
      }

      // Asking again tells nobody anything new.
      asker.ask(sequence);
      expect((await asker.next<CoachAnswerMessage>()).advice!.best, idea);
      expect(await other.rest(), isEmpty);

      // The advice is a move that counts.
      asker.send(
        SubmitMatchActionMessage(
          expectedSequence: sequence,
          action: idea.action,
        ),
      );
      final next = await other.next<MatchSnapshotMessage>();
      expect(next.state.sequence, sequence + 1);
      expect(next.coachedSeats, {seat});

      // It stays so for somebody who comes later.
      final late = await sit(blue, matchId);
      expect((await late.next<MatchSnapshotMessage>()).coachedSeats, {seat});
    },
  );

  test('there is no advice for the past, or for who only watches', () async {
    final matchId = await startRoom();
    final (asker, other, _, sequence) = await sitBoth(matchId);
    asker.ask(sequence + 1);
    expect((await asker.next<CoachAnswerMessage>()).failed, isTrue);
    final watcher = await watch(matchId)
      ..ask(sequence);
    expect((await watcher.next<CoachAnswerMessage>()).failed, isTrue);
    expect((await other.rest()).whereType<MatchSnapshotMessage>(), isEmpty);

    // It is not their choice, so there is nothing to say.
    other.ask(sequence);
    final answer = await other.next<CoachAnswerMessage>();
    expect((answer.failed, answer.advice), (false, null));
  });

  test('the host can leave it out, also for the rematch', () async {
    final matchId = await startRoom(allowCoach: false);
    final (asker, other, _, sequence) = await sitBoth(matchId);
    asker
      ..send(const RequestResyncMessage())
      ..ask(sequence);
    expect((await asker.next<MatchSnapshotMessage>()).allowsCoach, isFalse);
    expect((await asker.next<CoachAnswerMessage>()).failed, isTrue);
    expect(await other.rest(), isEmpty);

    asker.send(
      SubmitMatchActionMessage(
        expectedSequence: sequence,
        action: const ConcedeAction(),
      ),
    );
    for (final seat in [asker, other]) {
      await seat.next<MatchRematchMessage>();
      seat.send(const AskForRematchMessage());
    }
    String? next;
    while (next == null) {
      next = (await other.next<MatchRematchMessage>()).nextMatchId;
    }
    final row = await server.database.matchRepository.findById(next);
    expect(row!.allowCoach, isFalse);
  });

  test('players who found each other in the queue can ask it', () async {
    await red.call(
      enqueueMatchmaking,
      EnqueueMatchmakingRequest(mode: .ranked, deckId: redDeck.id),
    );
    final paired = await blue.call(
      enqueueMatchmaking,
      EnqueueMatchmakingRequest(mode: .ranked, deckId: blueDeck.id),
    );
    final (asker, _, _, sequence) = await sitBoth(
      paired.valueOrNull!.matchedMatchId!,
    );
    asker.ask(sequence);
    expect((await asker.next<CoachAnswerMessage>()).advice, isNotNull);
  });

  test('two windows that ask at once both get the same advice', () async {
    final matchId = await startRoom();
    final (asker, _, seat, sequence) = await sitBoth(matchId);
    final second = await sit(seat == .p1 ? red : blue, matchId);
    asker
      ..ask(sequence)
      ..ask(sequence);
    second.ask(sequence);
    final answers = [
      await asker.next<CoachAnswerMessage>(),
      await asker.next<CoachAnswerMessage>(),
      await second.next<CoachAnswerMessage>(),
    ];
    for (final answer in answers) {
      expect(answer.failed, isFalse);
      expect(answer.toJson(), answers.first.toJson());
    }
  });

  test('that somebody asked stays known, also after the end', () async {
    final matchId = await startRoom();
    final (asker, other, seat, sequence) = await sitBoth(matchId);
    asker.ask(sequence);
    await asker.next<CoachAnswerMessage>();
    final kept = await server.database.matchRepository.findById(matchId);
    expect(kept!.coachedSeats, {seat});

    other.send(
      SubmitMatchActionMessage(
        expectedSequence: sequence,
        action: const ConcedeAction(),
      ),
    );
    await other.next<MatchRematchMessage>();
    other.send(const RequestResyncMessage());
    final after = await other.next<MatchSnapshotMessage>();
    expect(after.state.isGameOver, isTrue);
    expect(after.coachedSeats, {seat});
  });
}
