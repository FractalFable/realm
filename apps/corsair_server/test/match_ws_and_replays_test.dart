import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

Future<(Map<String, Object?>, MatchServerMessage)> _nextMessage(
  StreamIterator<String> iter,
) async {
  expect(
    await iter.moveNext().timeout(const Duration(seconds: 5)),
    isTrue,
    reason: 'Expected next WebSocket message.',
  );
  final raw = jsonDecode(iter.current) as Map<String, Object?>;
  return (raw, MatchServerMessage.fromJson(raw));
}

Future<MatchSnapshotMessage> _nextSnapshot(StreamIterator<String> iter) async {
  for (var i = 0; i < 6; i++) {
    final (_, msg) = await _nextMessage(iter);
    if (msg is MatchSnapshotMessage) {
      return msg;
    }
  }
  fail('Did not receive a MatchSnapshotMessage.');
}

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test('authoritative match WS enforces turn/sequence, redacts hidden info, updates Elo, and serves completed replay', () async {
    final server = await openCorsairServer(postgres);
    final (p1, _) = await registerTestPlayer(
      server,
      email: 'p1@example.com',
      handle: 'RedCaptain',
    );
    final (p2, _) = await registerTestPlayer(
      server,
      email: 'p2@example.com',
      handle: 'BlueCaptain',
    );
    final (spec, _) = await registerTestPlayer(
      server,
      email: 'spec@example.com',
      handle: 'WatcherOne',
    );

    final p1Deck = await saveStarterDeck(p1);
    final p2Deck = await saveStarterDeck(p2, color: .blue);

    // Pair via ranked matchmaking so Elo updates on match completion.
    await p1.call(
      enqueueMatchmaking,
      EnqueueMatchmakingRequest(mode: .ranked, deckId: p1Deck.id),
    );
    final paired = await p2.call(
      enqueueMatchmaking,
      EnqueueMatchmakingRequest(mode: .ranked, deckId: p2Deck.id),
    );
    final matchId = paired.valueOrNull!.matchedMatchId!;

    // Replay must be refused while the match is still active.
    final activeReplay = await p1.call(
      getReplay,
      GetReplayRequest(matchId: matchId),
    );
    expect(activeReplay.errorOrNull?.code, ApiErrorCode.forbidden);

    // Connect P1, P2, and Spectator sockets.
    final ws1 = await p1.connectMatch(matchId);
    final ws2 = await p2.connectMatch(matchId);
    final wsSpec = await spec.connectMatch(matchId);
    addTearDown(() async {
      await ws1.close();
      await ws2.close();
      await wsSpec.close();
    });

    void sendFor(PlayerSeat seat, MatchClientMessage msg) =>
        (seat == .p1 ? ws1 : ws2).add(jsonEncode(msg.toJson()));

    final it1 = StreamIterator<String>(ws1.cast<String>());
    final it2 = StreamIterator<String>(ws2.cast<String>());
    final itSpec = StreamIterator<String>(wsSpec.cast<String>());

    for (final guest in [it1, it2, itSpec]) {
      expect((await _nextMessage(guest)).$2, isA<MatchLooksMessage>());
    }
    final (raw1, msg1) = await _nextMessage(it1);
    final (_, msg2) = await _nextMessage(it2);
    final (rawSpec, msgSpec) = await _nextMessage(itSpec);

    expect(msg1, isA<MatchSnapshotMessage>());
    expect(msg2, isA<MatchSnapshotMessage>());
    expect(msgSpec, isA<MatchSnapshotMessage>());

    final snap1 = msg1 as MatchSnapshotMessage;
    final snap2 = msg2 as MatchSnapshotMessage;
    final snapSpec = msgSpec as MatchSnapshotMessage;

    expect(snap1.state.viewer, ViewerRole.p1);
    expect(snap2.state.viewer, ViewerRole.p2);
    expect(snapSpec.state.viewer, ViewerRole.spectator);
    expect(
      (raw1['state']! as Map<String, Object?>).containsKey('rngState'),
      isFalse,
    );

    // Each player gets their own deck, and those who watch get none.
    expect(snap1.ownDeck!.leaderId, snap1.state.p1.leader.cardId);
    expect(snap2.ownDeck!.leaderId, snap2.state.p2.leader.cardId);
    expect(snap1.ownDeck!.leaderId, isNot(snap2.ownDeck!.leaderId));
    expect(snap1.ownDeck!.mainDeckCount, 50);
    expect(rawSpec.containsKey('ownDeck'), isFalse);

    // Ping -> Pong works.
    ws1.add(jsonEncode(const PingMatchMessage().toJson()));
    MatchServerMessage? pong;
    for (var i = 0; i < 4; i++) {
      final (_, m) = await _nextMessage(it1);
      if (m is MatchPongMessage) {
        pong = m;
        break;
      }
    }
    expect(pong, isA<MatchPongMessage>());

    // Determine who decides turn order (p1 or p2) and verify out-of-turn rejection.
    final decider = snap1.state.pendingPrompt!.player;
    final nonDeciderIt = decider == .p1 ? it2 : it1;

    sendFor(
      decider.opponent,
      const SubmitMatchActionMessage(
        expectedSequence: 0,
        action: ChooseTurnOrderAction(goFirst: true),
      ),
    );
    MatchActionRejectedMessage? outOfTurn;
    for (var i = 0; i < 4; i++) {
      final (_, m) = await _nextMessage(nonDeciderIt);
      if (m is MatchActionRejectedMessage) {
        outOfTurn = m;
        break;
      }
    }
    expect(outOfTurn?.code, RuleErrorCode.notYourTurn);

    // Spectator cannot submit actions.
    wsSpec.add(
      jsonEncode(
        const SubmitMatchActionMessage(
          expectedSequence: 0,
          action: ConcedeAction(),
        ).toJson(),
      ),
    );
    MatchActionRejectedMessage? specRejected;
    for (var i = 0; i < 4; i++) {
      final (_, m) = await _nextMessage(itSpec);
      if (m is MatchActionRejectedMessage) {
        specRejected = m;
        break;
      }
    }
    expect(specRejected?.code, RuleErrorCode.notYourTurn);

    // Stale expectedSequence is rejected.
    sendFor(
      decider,
      const SubmitMatchActionMessage(
        expectedSequence: 99,
        action: ChooseTurnOrderAction(goFirst: true),
      ),
    );
    final (_, staleMsg) = await _nextMessage(decider == .p1 ? it1 : it2);
    expect(staleMsg, isA<MatchActionRejectedMessage>());
    expect((staleMsg as MatchActionRejectedMessage).currentSequence, 0);

    // Decider chooses turn order -> both players draw 5 opening cards!
    sendFor(
      decider,
      const SubmitMatchActionMessage(
        expectedSequence: 0,
        action: ChooseTurnOrderAction(goFirst: true),
      ),
    );

    final afterOrder1 = await _nextSnapshot(it1);
    final afterOrder2 = await _nextSnapshot(it2);
    final afterOrderSpec = await _nextSnapshot(itSpec);

    // HIDDEN-INFO REDACTION CHECK:
    // P1 sees own 5-card hand, NEVER P2's hand.
    expect(afterOrder1.state.p1.visibleHand, hasLength(5));
    expect(afterOrder1.state.p2.visibleHand, isNull);
    expect(afterOrder1.state.p2.handCount, 5);
    // P2 sees own 5-card hand, NEVER P1's hand.
    expect(afterOrder2.state.p2.visibleHand, hasLength(5));
    expect(afterOrder2.state.p1.visibleHand, isNull);
    expect(afterOrder2.state.p1.handCount, 5);
    // Spectator sees NEITHER hand.
    expect(afterOrderSpec.state.p1.visibleHand, isNull);
    expect(afterOrderSpec.state.p2.visibleHand, isNull);

    // Both players keep opening hands -> Life cards dealt face-down.
    final firstPlayer = afterOrder1.state.firstPlayer;

    sendFor(
      firstPlayer,
      SubmitMatchActionMessage(
        expectedSequence: afterOrder1.state.sequence,
        action: const MulliganAction(keepHand: true),
      ),
    );
    final afterM1 = await _nextSnapshot(it1);
    await _nextSnapshot(it2);
    await _nextSnapshot(itSpec);

    sendFor(
      firstPlayer.opponent,
      SubmitMatchActionMessage(
        expectedSequence: afterM1.state.sequence,
        action: const MulliganAction(keepHand: true),
      ),
    );
    final turn1P1 = await _nextSnapshot(it1);
    final turn1P2 = await _nextSnapshot(it2);
    final turn1Spec = await _nextSnapshot(itSpec);

    expect(turn1P1.state.phase, TurnPhase.main);
    expect(turn1P1.state.p1.life, isNotEmpty);
    expect(
      turn1P1.state.p1.life.every(
        (slot) => !slot.faceUp && slot.cardId == null,
      ),
      isTrue,
    );
    expect(
      turn1P2.state.p2.life.every(
        (slot) => !slot.faceUp && slot.cardId == null,
      ),
      isTrue,
    );
    expect(
      turn1Spec.state.p1.life.every(
        (slot) => !slot.faceUp && slot.cardId == null,
      ),
      isTrue,
    );

    // P2 concedes -> P1 wins, Elo updates, replay becomes available.
    ws2.add(
      jsonEncode(
        SubmitMatchActionMessage(
          expectedSequence: turn1P2.state.sequence,
          action: const ConcedeAction(),
        ).toJson(),
      ),
    );
    final finalSnap = await _nextSnapshot(it1);
    expect(finalSnap.state.isGameOver, isTrue);
    expect(finalSnap.state.winner, PlayerSeat.p1);
    expect(finalSnap.state.endReason, EndReason.concede);

    // Elo and win/loss counters updated in player_profiles.
    final p1Profile = (await p1.call(
      getMyProfile,
      const EmptyPayload(),
    )).valueOrNull!;
    final p2Profile = (await p2.call(
      getMyProfile,
      const EmptyPayload(),
    )).valueOrNull!;
    expect(p1Profile.wins, 1);
    expect(p1Profile.mmrRanked, greaterThan(1000));
    expect(p2Profile.losses, 1);
    expect(p2Profile.mmrRanked, lessThan(1000));

    // Replays list and full replay retrieval work and deterministically replay.
    final replaysList = await p1.call(listReplays, const EmptyPayload());
    expect(replaysList.valueOrNull?.replays, hasLength(1));
    expect(replaysList.valueOrNull?.replays.single.matchId, matchId);

    final replayRes = await p1.call(
      getReplay,
      GetReplayRequest(matchId: matchId),
    );
    expect(replayRes.isOk, isTrue);
    final replay = replayRes.valueOrNull!;
    expect(replay.summary.winnerSeat, PlayerSeat.p1);
    expect(replay.record.actions, hasLength(4));

    final replayed = replayToStep(
      buildStarterCatalog(),
      replay.record,
      replay.record.actions.length,
    );
    expect(replayed.isOk, isTrue);
    expect(replayed.valueOrNull?.isGameOver, isTrue);
    expect(replayed.valueOrNull?.winner, PlayerSeat.p1);
  });

  test('spectators are rejected when allowSpectators is false, and disconnect grace timer forfeits', () async {
    final server = await openCorsairServer(
      postgres,
      disconnectGrace: const Duration(milliseconds: 120),
    );
    final (host, _) = await registerTestPlayer(
      server,
      email: 'no-spec-host@example.com',
      handle: 'PrivateHost',
    );
    final (guest, _) = await registerTestPlayer(
      server,
      email: 'no-spec-guest@example.com',
      handle: 'PrivateGuest',
    );
    final (outsider, _) = await registerTestPlayer(
      server,
      email: 'outsider@example.com',
      handle: 'OutsiderOne',
    );

    final hostDeck = await saveStarterDeck(host, color: .green);
    final guestDeck = await saveStarterDeck(guest, color: .yellow);

    final room = (await host.call(
      createRoom,
      CreateRoomRequest(
        title: 'Private Duel',
        visibility: .privateRoom,
        deckId: hostDeck.id,
        allowSpectators: false,
      ),
    )).valueOrNull!;

    final joined = (await guest.call(
      joinRoom,
      JoinRoomRequest(code: room.code, deckId: guestDeck.id),
    )).valueOrNull!;
    final matchId = joined.matchId!;

    // Spectator connection is rejected with HTTP 403.
    await expectLater(
      outsider.connectMatch(matchId),
      throwsA(
        isA<WebSocketException>().having(
          (e) => e.httpStatusCode,
          'httpStatusCode',
          403,
        ),
      ),
    );

    // Connect host and guest, then drop guest so the grace timer fires.
    final hostWs = await host.connectMatch(matchId);
    final guestWs = await guest.connectMatch(matchId);
    addTearDown(hostWs.close);

    final hostIt = StreamIterator<String>(hostWs.cast<String>());
    final guestIt = StreamIterator<String>(guestWs.cast<String>());
    await _nextSnapshot(hostIt);
    await _nextSnapshot(guestIt);

    await guestWs.close();

    MatchPresenceMessage? offlinePresence;
    MatchSnapshotMessage? forfeitSnap;
    for (var i = 0; i < 6 && forfeitSnap == null; i++) {
      final (_, msg) = await _nextMessage(hostIt);
      if (msg is MatchPresenceMessage && !msg.connected) {
        offlinePresence = msg;
      } else if (msg is MatchSnapshotMessage && msg.state.isGameOver) {
        forfeitSnap = msg;
      }
    }
    expect(offlinePresence?.seat, PlayerSeat.p2);
    expect(offlinePresence?.reconnectRemainingMs, isNotNull);
    expect(forfeitSnap?.state.winner, PlayerSeat.p1);
    expect(forfeitSnap?.state.endReason, EndReason.disconnectForfeit);
  });
}
