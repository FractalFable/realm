import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

const _concurrentMatchCount = 20;
const _maxActionsPerMatch = 200;
const _wsTimeout = Duration(seconds: 30);

final class _RawMessage {
  const _RawMessage(this.json, this.decoded);
  final Map<String, Object?> json;
  final MatchServerMessage decoded;
}

final class _MatchViewer {
  _MatchViewer({
    required this.browser,
    required this.matchId,
    required this.role,
    required WebSocket socket,
  }) : _socket = socket,
       _subscription = socket.cast<String>().listen(null) {
    _attach(_subscription);
  }

  final TestBrowser browser;
  final String matchId;
  final ViewerRole role;
  WebSocket _socket;
  StreamSubscription<String> _subscription;
  final StreamController<_RawMessage> _controller =
      StreamController<_RawMessage>();
  late final StreamIterator<_RawMessage> _iterator = StreamIterator(
    _controller.stream,
  );
  int? lastSequence;

  void _attach(StreamSubscription<String> sub) {
    sub
      ..onData((raw) {
        if (_controller.isClosed) {
          return;
        }
        final json = jsonDecode(raw) as Map<String, Object?>;
        _controller.add(_RawMessage(json, MatchServerMessage.fromJson(json)));
      })
      ..onError((Object error, StackTrace stack) {
        if (!_controller.isClosed) {
          _controller.addError(error, stack);
        }
      });
  }

  void send(MatchClientMessage message) =>
      _socket.add(jsonEncode(message.toJson()));

  Future<_RawMessage> nextRaw() async {
    expect(
      await _iterator.moveNext().timeout(_wsTimeout),
      isTrue,
      reason: 'Expected next WS message for ${role.name} in $matchId.',
    );
    return _iterator.current;
  }

  Future<(Map<String, Object?>, MatchSnapshotMessage)> nextSnapshot() async {
    for (var i = 0; i < 12; i++) {
      final msg = await nextRaw();
      if (msg.decoded case final MatchSnapshotMessage snap) {
        return (msg.json, snap);
      }
      if (msg.decoded case final MatchActionRejectedMessage rejected) {
        fail(
          'Unexpected MatchActionRejectedMessage for ${role.name} in $matchId: '
          '${rejected.code.name} (${rejected.message})',
        );
      }
    }
    fail('No MatchSnapshotMessage for ${role.name} in $matchId.');
  }

  Future<MatchPresenceMessage> nextPresence({required bool connected}) async {
    for (var i = 0; i < 12; i++) {
      final msg = await nextRaw();
      if (msg.decoded case final MatchPresenceMessage presence
          when presence.connected == connected) {
        return presence;
      }
    }
    fail('No MatchPresenceMessage(connected: $connected) for ${role.name}.');
  }

  Future<MatchActionRejectedMessage> nextRejection() async {
    for (var i = 0; i < 12; i++) {
      final msg = await nextRaw();
      if (msg.decoded case final MatchActionRejectedMessage rejected) {
        return rejected;
      }
    }
    fail('No MatchActionRejectedMessage for ${role.name} in $matchId.');
  }

  Future<void> disconnect() async {
    await _subscription.cancel();
    await _socket.close();
  }

  Future<void> reconnect() async {
    _socket = await browser.connectMatch(matchId);
    _subscription = _socket.cast<String>().listen(null);
    _attach(_subscription);
  }

  Future<void> dispose() async {
    await _subscription.cancel();
    await _socket.close();
    await _iterator.cancel();
    await _controller.close();
  }
}

void _collectInstanceIds(Object? node, Set<String> out) {
  if (node is Map<String, Object?>) {
    final id = node['instanceId'];
    if (id is String) {
      out.add(id);
    }
    for (final value in node.values) {
      _collectInstanceIds(value, out);
    }
  } else if (node is List<Object?>) {
    for (final item in node) {
      _collectInstanceIds(item, out);
    }
  }
}

void _require(bool condition, String message) {
  if (!condition) {
    throw TestFailure(message);
  }
}

bool _jsonEquals(Object? a, Object? b) {
  if (identical(a, b) || a == b) {
    return true;
  }
  if (a is Map<String, Object?> && b is Map<String, Object?>) {
    if (a.length != b.length) {
      return false;
    }
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) ||
          !_jsonEquals(entry.value, b[entry.key])) {
        return false;
      }
    }
    return true;
  }
  if (a is List<Object?> && b is List<Object?>) {
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) {
        return false;
      }
    }
    return true;
  }
  return false;
}

void _assertNoHiddenLeaks({
  required Map<String, Object?> rawEnvelope,
  required MatchSnapshotMessage snap,
  required GameState expectedState,
  required ViewerRole viewer,
}) {
  final stateJson = rawEnvelope['state']! as Map<String, Object?>;
  _require(!stateJson.containsKey('rngState'), 'Leaked rngState to $viewer.');

  final projected = projectGameState(expectedState, viewer);
  _require(snap.state.viewer == viewer, 'Snapshot viewer mismatch.');
  _require(
    _jsonEquals(stateJson, projected.toJson()),
    'Snapshot JSON diverged from projectGameState for ${viewer.name}.',
  );

  final seenIds = <String>{};
  _collectInstanceIds(stateJson, seenIds);

  for (final seat in PlayerSeat.values) {
    final boardJson = stateJson[seat.name]! as Map<String, Object?>;
    _require(!boardJson.containsKey('deck'), 'Leaked deck to ${viewer.name}.');
    _require(boardJson.containsKey('deckCount'), 'Missing deckCount.');

    final authBoard = expectedState.boardOf(seat);
    final isOwnSeat = viewer.seat == seat;
    _require(
      boardJson.containsKey('visibleHand') == isOwnSeat,
      'visibleHand presence mismatch for ${seat.name} -> ${viewer.name}.',
    );
    if (!isOwnSeat) {
      _require(
        snap.state.boardOf(seat).visibleHand == null,
        'Leaked opponent hand to ${viewer.name}.',
      );
    }

    // A player sees the cards that they are putting in order, and only them.
    final ordering = {
      if (expectedState.pendingPrompt
          case ArrangeCardsPrompt(:final player, :final cards)
          when viewer.seat == player)
        for (final card in cards) card.instanceId,
    };
    for (final card in authBoard.deck) {
      _require(
        !seenIds.contains(card.instanceId) ||
            ordering.contains(card.instanceId),
        'Leaked deck card ${card.instanceId} to ${viewer.name}.',
      );
    }
    if (!isOwnSeat) {
      for (final card in authBoard.hand) {
        _require(
          !seenIds.contains(card.instanceId),
          'Leaked hand card ${card.instanceId} to ${viewer.name}.',
        );
      }
    }

    final projLife = snap.state.boardOf(seat).life;
    _require(projLife.length == authBoard.life.length, 'Life length mismatch.');
    for (var i = 0; i < projLife.length; i++) {
      if (!authBoard.life[i].faceUp) {
        _require(
          !seenIds.contains(authBoard.life[i].instanceId),
          'Leaked face-down life instanceId to ${viewer.name}.',
        );
        _require(!projLife[i].faceUp, 'Face-down life marked faceUp.');
        _require(projLife[i].cardId == null, 'Leaked face-down life cardId.');
        _require(
          projLife[i].instanceId == '${seat.name}_life_$i',
          'Unexpected opaque life ID.',
        );
      }
    }
  }
}

void _recordSequence(_MatchViewer viewer, int nextSeq, {bool strict = true}) {
  final prev = viewer.lastSequence;
  if (prev != null) {
    if (strict) {
      expect(nextSeq, greaterThan(prev), reason: '${viewer.role.name} seq');
    } else {
      expect(
        nextSeq,
        greaterThanOrEqualTo(prev),
        reason: '${viewer.role.name} reconnect seq',
      );
    }
  }
  viewer.lastSequence = nextSeq;
}

Future<void> _verifySnapshot(
  _MatchViewer viewer,
  GameState authoritative, {
  bool strictSequence = true,
}) async {
  final (raw, snap) = await viewer.nextSnapshot();
  _recordSequence(viewer, snap.state.sequence, strict: strictSequence);
  _assertNoHiddenLeaks(
    rawEnvelope: raw,
    snap: snap,
    expectedState: authoritative,
    viewer: viewer.role,
  );
}

Future<String> _createRoomMatch({
  required TestBrowser host,
  required TestBrowser guest,
  required String hostDeckId,
  required String guestDeckId,
  required int index,
}) async {
  final created = await host.call(
    createRoom,
    CreateRoomRequest(
      title: 'Load Match $index',
      visibility: .privateRoom,
      deckId: hostDeckId,
    ),
  );
  expect(created.isOk, isTrue, reason: 'createRoom $index failed');
  final joined = await guest.call(
    joinRoom,
    JoinRoomRequest(code: created.valueOrNull!.code, deckId: guestDeckId),
  );
  expect(joined.isOk, isTrue, reason: 'joinRoom $index failed');
  return joined.valueOrNull!.matchId!;
}

Future<int> _runMatch({
  required RunningCorsairServer server,
  required TestBrowser p1,
  required TestBrowser p2,
  required TestBrowser spec,
  required String matchId,
  required CardCatalog catalog,
  required bool testReconnect,
  required bool testDuplicateSequence,
}) async {
  final bot = SoloBot(catalog);
  final engine = GameEngine(catalog);
  final v1 = _MatchViewer(
    browser: p1,
    matchId: matchId,
    role: .p1,
    socket: await p1.connectMatch(matchId),
  );
  final v2 = _MatchViewer(
    browser: p2,
    matchId: matchId,
    role: .p2,
    socket: await p2.connectMatch(matchId),
  );
  final vSpec = _MatchViewer(
    browser: spec,
    matchId: matchId,
    role: .spectator,
    socket: await spec.connectMatch(matchId),
  );
  try {
    var authState = server.database.matches.cachedMatch(matchId)!.state;
    await Future.wait([
      _verifySnapshot(v1, authState, strictSequence: false),
      _verifySnapshot(v2, authState, strictSequence: false),
      _verifySnapshot(vSpec, authState, strictSequence: false),
    ]);

    var actionsPlayed = 0;
    var checkedDuplicate = false;
    var checkedReconnect = false;

    while (!authState.isGameOver && actionsPlayed < _maxActionsPerMatch) {
      final actor =
          authState.pendingPrompt?.player ??
          authState.battle?.waitingPlayer(authState) ??
          authState.activePlayer;
      final actorViewer = actor == .p1 ? v1 : v2;
      final action = bot.chooseAction(authState, actor);
      final expectedSequence = authState.sequence;

      final expectedNext = engine.applyAction(authState, actor, action);
      expect(
        expectedNext.isOk,
        isTrue,
        reason: 'Bot chose illegal action $action: ${expectedNext.errorOrNull}',
      );
      authState = expectedNext.valueOrNull!;

      actorViewer.send(
        SubmitMatchActionMessage(
          expectedSequence: expectedSequence,
          action: action,
        ),
      );
      await Future.wait([
        _verifySnapshot(v1, authState),
        _verifySnapshot(v2, authState),
        _verifySnapshot(vSpec, authState),
      ]);
      actionsPlayed++;

      if (testDuplicateSequence && !checkedDuplicate && !authState.isGameOver) {
        checkedDuplicate = true;
        actorViewer.send(
          SubmitMatchActionMessage(
            expectedSequence: expectedSequence,
            action: action,
          ),
        );
        final rejected = await actorViewer.nextRejection();
        expect(rejected.currentSequence, authState.sequence);
        expect(rejected.code, RuleErrorCode.wrongPhase);
      }

      if (testReconnect &&
          !checkedReconnect &&
          actionsPlayed >= 6 &&
          !authState.isGameOver) {
        checkedReconnect = true;
        await v2.disconnect();
        final off1 = await v1.nextPresence(connected: false);
        final offSpec = await vSpec.nextPresence(connected: false);
        expect(off1.seat, PlayerSeat.p2);
        expect(off1.reconnectRemainingMs, isNotNull);
        expect(offSpec.seat, PlayerSeat.p2);

        await v2.reconnect();
        final on1 = await v1.nextPresence(connected: true);
        final onSpec = await vSpec.nextPresence(connected: true);
        expect(on1.seat, PlayerSeat.p2);
        expect(onSpec.seat, PlayerSeat.p2);
        await _verifySnapshot(v2, authState, strictSequence: false);
      }
    }

    if (authState.isGameOver) {
      final replay = await p1.call(
        getReplay,
        GetReplayRequest(matchId: matchId),
      );
      expect(replay.isOk, isTrue);
      expect(replay.valueOrNull!.record.actions.length, authState.sequence);
    }
    return actionsPlayed;
  } finally {
    await Future.wait([v1.dispose(), v2.dispose(), vSpec.dispose()]);
  }
}

extension on ActiveBattle {
  PlayerSeat waitingPlayer(GameState state) => switch (step) {
    .block || .counter => defenderSeat,
    .attack || .damage => state.activePlayer,
  };
}

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test('20 concurrent matches enforce projections, monotonic sequences, duplicate rejection, and reconnect resume', () async {
    final server = await openCorsairServer(
      postgres,
      // Longer than a slow machine needs for the reconnect.
      disconnectGrace: const Duration(minutes: 1),
      // Raise the per-peer window cap for fast bot soak traffic; rate limiting
      // itself is covered by match_ws_hardening_test.dart.
      maxMessagesPerWindow: 500,
    );
    final (p1, p1Session) = await registerTestPlayer(
      server,
      email: 'load-p1@example.com',
      handle: 'LoadCaptainA',
    );
    final (p2, p2Session) = await registerTestPlayer(
      server,
      email: 'load-p2@example.com',
      handle: 'LoadCaptainB',
    );
    final (spec, _) = await registerTestPlayer(
      server,
      email: 'load-spec@example.com',
      handle: 'LoadSpectator',
    );

    final p1Deck = await saveStarterDeck(p1);
    final p2Deck = await saveStarterDeck(p2, color: .blue);
    final catalog = buildStarterCatalog();

    // Create the first match via rooms; seed the remaining 19 directly so a
    // single test pair can stress-test 20 concurrent WS rooms despite the
    // single-active-match guard on createRoom/joinRoom.
    final matchIds = <String>[
      await _createRoomMatch(
        host: p1,
        guest: p2,
        hostDeckId: p1Deck.id,
        guestDeckId: p2Deck.id,
        index: 0,
      ),
    ];
    for (var i = 1; i < _concurrentMatchCount; i++) {
      final created = await server.database.matches.createMatch(
        mode: 'room',
        p1AccountId: p1Session.accountId,
        p2AccountId: p2Session.accountId,
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
      );
      expect(created.isOk, isTrue, reason: 'createMatch $i failed');
      matchIds.add(created.valueOrNull!.meta.id);
    }

    final counts = await Future.wait([
      for (var i = 0; i < matchIds.length; i++)
        _runMatch(
          server: server,
          p1: p1,
          p2: p2,
          spec: spec,
          matchId: matchIds[i],
          catalog: catalog,
          testReconnect: i == 0 || i == 10,
          testDuplicateSequence: i % 5 == 0,
        ),
    ]);

    expect(counts.every((c) => c > 0), isTrue);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('disconnect past short grace timer forfeits active match for seats and spectators', () async {
    final server = await openCorsairServer(
      postgres,
      disconnectGrace: const Duration(milliseconds: 200),
    );
    final (p1, _) = await registerTestPlayer(
      server,
      email: 'forfeit-p1@example.com',
      handle: 'GraceHost',
    );
    final (p2, _) = await registerTestPlayer(
      server,
      email: 'forfeit-p2@example.com',
      handle: 'GraceGuest',
    );
    final (spec, _) = await registerTestPlayer(
      server,
      email: 'forfeit-spec@example.com',
      handle: 'GraceWatcher',
    );
    final p1Deck = await saveStarterDeck(p1, color: .green);
    final p2Deck = await saveStarterDeck(p2, color: .yellow);
    final matchId = await _createRoomMatch(
      host: p1,
      guest: p2,
      hostDeckId: p1Deck.id,
      guestDeckId: p2Deck.id,
      index: 99,
    );

    final v1 = _MatchViewer(
      browser: p1,
      matchId: matchId,
      role: .p1,
      socket: await p1.connectMatch(matchId),
    );
    final v2 = _MatchViewer(
      browser: p2,
      matchId: matchId,
      role: .p2,
      socket: await p2.connectMatch(matchId),
    );
    final vSpec = _MatchViewer(
      browser: spec,
      matchId: matchId,
      role: .spectator,
      socket: await spec.connectMatch(matchId),
    );
    addTearDown(() => Future.wait([v1.dispose(), vSpec.dispose()]));

    final initial = server.database.matches.cachedMatch(matchId)!.state;
    await Future.wait([
      _verifySnapshot(v1, initial, strictSequence: false),
      _verifySnapshot(v2, initial, strictSequence: false),
      _verifySnapshot(vSpec, initial, strictSequence: false),
    ]);

    await v2.dispose();
    final off1 = await v1.nextPresence(connected: false);
    final offSpec = await vSpec.nextPresence(connected: false);
    expect(off1.seat, PlayerSeat.p2);
    expect(off1.reconnectRemainingMs, isNotNull);
    expect(offSpec.seat, PlayerSeat.p2);

    final (_, forfeit1) = await v1.nextSnapshot();
    final (_, forfeitSpec) = await vSpec.nextSnapshot();
    expect(forfeit1.state.isGameOver, isTrue);
    expect(forfeit1.state.winner, PlayerSeat.p1);
    expect(forfeit1.state.endReason, EndReason.disconnectForfeit);
    expect(forfeit1.state.sequence, initial.sequence + 1);
    expect(forfeitSpec.state.winner, PlayerSeat.p1);
    expect(forfeitSpec.state.endReason, EndReason.disconnectForfeit);
    expect(forfeitSpec.state.sequence, initial.sequence + 1);
  });
}
