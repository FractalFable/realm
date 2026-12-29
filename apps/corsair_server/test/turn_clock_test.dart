import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_server/src/matches/turn_clock.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart' show openDatabase;
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

/// A player at the table, who can wait for a snapshot.
final class _Player(final PlayerSeat? seat, final WebSocket _socket) {
  late final StreamIterator<MatchServerMessage> _messages = StreamIterator(
    _socket.map(
      (raw) => MatchServerMessage.fromJson(
        jsonDecode(raw as String) as Map<String, Object?>,
      ),
    ),
  );

  Future<MatchSnapshotMessage> snapshot({
    bool Function(MatchSnapshotMessage)? where,
  }) async {
    while (await _messages.moveNext().timeout(const Duration(seconds: 12))) {
      if (_messages.current case final MatchSnapshotMessage message
          when where == null || where(message)) {
        return message;
      }
    }
    fail('The connection closed.');
  }

  /// Until the server offers another match.
  Future<MatchRematchMessage> rematch() async {
    while (await _messages.moveNext().timeout(const Duration(seconds: 12))) {
      if (_messages.current case final MatchRematchMessage message) {
        return message;
      }
    }
    fail('The connection closed.');
  }

  Future<MatchSnapshotMessage> end() =>
      snapshot(where: (message) => message.state.isGameOver);

  void act(GameAction action, {required int after}) => _socket.add(
    jsonEncode(
      SubmitMatchActionMessage(
        expectedSequence: after,
        action: action,
      ).toJson(),
    ),
  );

  Future<void> leave() => _socket.close();
}

void main() {
  const minute = Duration(minutes: 1);
  final start = DateTime.utc(2026, 12, 28, 12);

  group('TurnClock', () {
    final template = GameEngine(buildStarterCatalog())
        .createMatch(
          matchId: 'clock',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 1,
        )
        .valueOrNull!;
    // Whom the match waits for is all that the clock looks at.
    GameState waiting(PlayerSeat seat, {int turn = 1}) => template.copyWith(
      turnNumber: turn,
      pendingPrompt: MulliganPrompt(player: seat),
    );
    DateTime at(int seconds) => start.add(Duration(seconds: seconds));

    test('only the time of the player whose move it is runs', () {
      final clock = TurnClock(minute)
        ..follow(waiting(.p1), at(0))
        ..follow(waiting(.p2), at(15));
      expect(clock.seat, PlayerSeat.p2);
      expect(clock.leftAt(at(15)), minute);
      clock.follow(waiting(.p1), at(35));
      expect(clock.leftAt(at(35)), const Duration(seconds: 45));
      expect(clock.leftAt(at(300)), Duration.zero);
    });

    test('a move of the same player gives no new time, but a turn does', () {
      final clock = TurnClock(minute)
        ..follow(waiting(.p1), at(0))
        ..follow(waiting(.p1), at(30))
        ..follow(waiting(.p1), at(50));
      expect(clock.leftAt(at(50)), const Duration(seconds: 10));
      clock.follow(waiting(.p1, turn: 2), at(55));
      expect(clock.leftAt(at(55)), minute);
    });

    test('nobody gets the match back without time to react', () {
      final clock = TurnClock(minute)
        ..follow(waiting(.p1), at(0))
        ..follow(waiting(.p2), at(59))
        ..follow(waiting(.p1), at(60));
      expect(clock.leftAt(at(60)), clock.atLeast);
      // Never more than a turn has.
      final short = TurnClock(const Duration(seconds: 2))
        ..follow(waiting(.p1), at(0));
      expect(short.leftAt(at(0)), const Duration(seconds: 2));
    });

    test('it stops at the end, and time never runs backward', () {
      final clock = TurnClock(minute)..follow(waiting(.p1), at(0));
      expect(clock.leftAt(at(-100)), minute);
      clock.follow(
        template.copyWith(phase: .gameOver, clearPrompt: true),
        at(5),
      );
      expect(clock.seat, isNull);
    });
  });

  group('in a match', () {
    late TestPostgres postgres;
    setUpAll(() async => postgres = await TestPostgres.start());
    tearDownAll(() => postgres.stop());

    Future<
      ({
        String id,
        RunningCorsairServer server,
        Future<_Player> Function(PlayerSeat? seat) join,
        TestBrowser p1,
      })
    >
    open({
      required Duration? limit,
      DateTime Function() clock = DateTime.now,
      Duration grace = const Duration(seconds: 90),
      String? database,
    }) async {
      final server = await openCorsairServer(
        postgres,
        databaseName: database,
        turnLimit: limit,
        disconnectGrace: grace,
        clock: clock,
      );
      Future<TestBrowser> register(String name) async =>
          (await registerTestPlayer(
            server,
            email: '$name@example.com',
            handle: name,
          )).$1;
      final p1 = await register('First');
      final p2 = await register('Second');
      final watcher = await register('Watcher');
      final room = (await p1.call(
        createRoom,
        CreateRoomRequest(
          title: 'Room',
          visibility: .privateRoom,
          deckId: (await saveStarterDeck(p1)).id,
        ),
      )).valueOrNull!;
      final id = (await p2.call(
        joinRoom,
        JoinRoomRequest(
          code: room.code,
          deckId: (await saveStarterDeck(p2, color: .blue)).id,
        ),
      )).valueOrNull!.matchId!;
      Future<_Player> join(PlayerSeat? seat) async {
        final browser = switch (seat) {
          .p1 => p1,
          .p2 => p2,
          null => watcher,
        };
        final socket = await browser.connectMatch(id);
        addTearDown(socket.close);
        return _Player(seat, socket);
      }

      return (id: id, server: server, join: join, p1: p1);
    }

    test('who takes too long loses, and it is in the history', () async {
      final match = await open(limit: const Duration(milliseconds: 700));
      final p1 = await match.join(.p1);
      final p2 = await match.join(.p2);
      final slow = (await p1.snapshot()).turnClock!.seat;
      for (final player in [p1, p2]) {
        final end = await player.end();
        expect(end.state.winner, slow.opponent);
        expect(end.state.endReason, EndReason.timeLimit);
        expect(end.turnClock, isNull);
        expect(end.state.log.last.message, contains('ran out of time'));
        expect((await player.rematch()).opponentHere, isTrue);
      }
      final replays = (await match.p1.call(
        listReplays,
        const EmptyPayload(),
      )).valueOrNull!.replays;
      expect(replays.single.endReason, EndReason.timeLimit);
      expect(replays.single.winnerSeat, slow.opponent);
      // Opened again, it is still over for the same reason.
      final again = await (await match.join(.p1)).snapshot();
      expect(again.state.endReason, EndReason.timeLimit);
      expect(
        (await match.p1.call(
          getMyActiveMatch,
          const EmptyPayload(),
        )).valueOrNull!.match,
        isNull,
      );
    });

    test('a player who never comes loses, too', () async {
      final match = await open(limit: const Duration(milliseconds: 700));
      // Only watching starts no clock.
      final watcher = await match.join(null);
      final seen = await watcher.snapshot();
      expect(seen.turnClock, isNull);
      final absent = seen.state.pendingPrompt!.player;
      final present = await match.join(absent.opponent);
      expect((await present.snapshot()).turnClock?.seat, absent);
      expect((await watcher.snapshot()).turnClock?.seat, absent);
      expect((await present.end()).state.winner, absent.opponent);
    });

    test('moves pass the time on, and leaving does not stop it', () async {
      var now = start;
      final match = await open(limit: minute, clock: () => now);
      final players = {
        for (final seat in PlayerSeat.values) seat: await match.join(seat),
      };
      final first = await players[PlayerSeat.p1]!.snapshot();
      final chooser = first.turnClock!.seat;
      expect(first.turnClock!.remainingMs, 60000);

      now = now.add(const Duration(seconds: 25));
      await players[chooser]!.leave();
      final back = await match.join(chooser);
      final resumed = await back.snapshot();
      expect(resumed.turnClock!.seat, chooser);
      expect(resumed.turnClock!.remainingMs, 35000);

      // A refused move does not help.
      back.act(const EndMainPhaseAction(), after: resumed.state.sequence);
      now = now.add(const Duration(seconds: 5));
      back.act(
        ChooseTurnOrderAction(goFirst: chooser == .p2),
        after: resumed.state.sequence,
      );
      // Now P1 decides about the opening hand, or P2 if they go first.
      final next = await back.snapshot(
        where: (message) => message.state.sequence > resumed.state.sequence,
      );
      final waitsFor = next.state.pendingPrompt!.player;
      expect(next.turnClock!.seat, waitsFor);
      expect(next.turnClock!.remainingMs, waitsFor == chooser ? 30000 : 60000);
    });

    test('without a limit there is no clock', () async {
      final match = await open(limit: null);
      final p1 = await match.join(.p1);
      expect((await p1.snapshot()).turnClock, isNull);
    });

    test('the end is tried again after the database has failed', () async {
      final name = await postgres.createDatabase();
      final match = await open(
        limit: const Duration(milliseconds: 500),
        database: name,
      );
      final pool = openDatabase(postgres.url(name));
      addTearDown(pool.close);
      await pool.execute(
        'ALTER TABLE matches ADD CONSTRAINT broken '
        "CHECK (status = 'active')",
      );
      final p1 = await match.join(.p1);
      await p1.snapshot();
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      final cached = match.server.database.matches.cachedMatch(match.id);
      expect(cached?.state.isGameOver, isFalse);
      await pool.execute('ALTER TABLE matches DROP CONSTRAINT broken');
      expect((await p1.end()).state.endReason, EndReason.timeLimit);
    });
  });
}
