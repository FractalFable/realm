import 'dart:async';
import 'dart:collection' show Queue;
import 'dart:convert';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

final class _WsInbox {
  _WsInbox(WebSocket socket) {
    _sub = socket.cast<String>().listen((raw) {
      final msg = MatchServerMessage.fromJson(
        jsonDecode(raw) as Map<String, Object?>,
      );
      final waiter = _waiter;
      if (waiter != null && !waiter.isCompleted) {
        _waiter = null;
        waiter.complete(msg);
      } else {
        _queue.addLast(msg);
      }
    }, onDone: _ended.complete);
  }

  final Completer<void> _ended = Completer<void>();

  /// Completes when the server has closed the connection.
  Future<void> get ended => _ended.future.timeout(const Duration(seconds: 5));

  late final StreamSubscription<String> _sub;
  final Queue<MatchServerMessage> _queue = Queue<MatchServerMessage>();
  Completer<MatchServerMessage>? _waiter;

  Future<MatchServerMessage> next({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (_queue.isNotEmpty) {
      return _queue.removeFirst();
    }
    final waiter = Completer<MatchServerMessage>();
    _waiter = waiter;
    try {
      return await waiter.future.timeout(timeout);
    } on TimeoutException {
      if (identical(_waiter, waiter)) {
        _waiter = null;
      }
      rethrow;
    }
  }

  Future<T> nextOfType<T extends MatchServerMessage>() async {
    for (var i = 0; i < 8; i++) {
      final msg = await next();
      if (msg is T) {
        return msg;
      }
    }
    fail('Did not receive $T.');
  }

  Future<void> expectNoMessage({
    Duration wait = const Duration(milliseconds: 180),
  }) async {
    if (_queue.isNotEmpty) {
      fail('Unexpected WS message already queued: ${_queue.first}');
    }
    final waiter = Completer<MatchServerMessage>();
    _waiter = waiter;
    try {
      final msg = await waiter.future.timeout(wait);
      fail('Unexpected WS message: $msg');
    } on TimeoutException {
      if (identical(_waiter, waiter)) {
        _waiter = null;
      }
    }
  }

  Future<void> close() => _sub.cancel();
}

Future<(String, TestBrowser, TestBrowser, TestBrowser)> _setupMatch(
  RunningCorsairServer server,
  String prefix,
) async {
  final (p1, _) = await registerTestPlayer(
    server,
    email: '$prefix-p1@example.com',
    handle: '${prefix}P1',
  );
  final (p2, _) = await registerTestPlayer(
    server,
    email: '$prefix-p2@example.com',
    handle: '${prefix}P2',
  );
  final (spec, _) = await registerTestPlayer(
    server,
    email: '$prefix-spec@example.com',
    handle: '${prefix}Spec',
  );
  final d1 = await saveStarterDeck(p1);
  final d2 = await saveStarterDeck(p2, color: .blue);
  final room = (await p1.call(
    createRoom,
    CreateRoomRequest(
      title: '$prefix Room',
      visibility: .privateRoom,
      deckId: d1.id,
    ),
  )).valueOrNull!;
  final joined = (await p2.call(
    joinRoom,
    JoinRoomRequest(code: room.code, deckId: d2.id),
  )).valueOrNull!;
  return (joined.matchId!, p1, p2, spec);
}

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  test('emotes relay to both seats and spectators, ignore spectators, and enforce cooldown', () async {
    var now = DateTime.utc(2026, 12, 25, 12);
    final server = await openCorsairServer(postgres, clock: () => now);
    final (matchId, p1, p2, spec) = await _setupMatch(server, 'Emote');

    final ws1 = await p1.connectMatch(matchId);
    final ws2 = await p2.connectMatch(matchId);
    final wsSpec = await spec.connectMatch(matchId);
    final in1 = _WsInbox(ws1);
    final in2 = _WsInbox(ws2);
    final inSpec = _WsInbox(wsSpec);
    addTearDown(() async {
      await Future.wait([in1.close(), in2.close(), inSpec.close()]);
      await Future.wait([ws1.close(), ws2.close(), wsSpec.close()]);
    });

    await Future.wait([
      in1.nextOfType<MatchSnapshotMessage>(),
      in2.nextOfType<MatchSnapshotMessage>(),
      inSpec.nextOfType<MatchSnapshotMessage>(),
    ]);

    // P1 sends an emote -> both seats and spectator receive it with sentAtMs.
    ws1.add(jsonEncode(const SendEmoteMessage(emote: .gg).toJson()));
    final e1 = await in1.nextOfType<MatchEmoteMessage>();
    final e2 = await in2.nextOfType<MatchEmoteMessage>();
    final eSpec = await inSpec.nextOfType<MatchEmoteMessage>();
    for (final e in [e1, e2, eSpec]) {
      expect(e.seat, PlayerSeat.p1);
      expect(e.emote, MatchEmote.gg);
      expect(e.sentAtMs, now.millisecondsSinceEpoch);
    }

    // P1's second emote within the cooldown is ignored.
    now = now.add(MatchEmote.cooldown - const Duration(seconds: 1));
    ws1.add(jsonEncode(const SendEmoteMessage(emote: .oops).toJson()));
    await in2.expectNoMessage();

    // Spectator emote is always ignored.
    wsSpec.add(jsonEncode(const SendEmoteMessage(emote: .nicePlay).toJson()));
    await in1.expectNoMessage();

    // P2 has an independent cooldown and can emote immediately.
    ws2.add(jsonEncode(const SendEmoteMessage(emote: .thinking).toJson()));
    final p2Emote1 = await in1.nextOfType<MatchEmoteMessage>();
    final p2EmoteSpec = await inSpec.nextOfType<MatchEmoteMessage>();
    expect(p2Emote1.seat, PlayerSeat.p2);
    expect(p2Emote1.emote, MatchEmote.thinking);
    expect(p2EmoteSpec.seat, PlayerSeat.p2);
    expect(p2EmoteSpec.emote, MatchEmote.thinking);

    // After cooldown expires (counted from P1's first emote), P1 can emote again.
    now = now.add(const Duration(seconds: 1));
    ws1.add(jsonEncode(const SendEmoteMessage(emote: .wellPlayed).toJson()));
    final p1Again = await inSpec.nextOfType<MatchEmoteMessage>();
    expect(p1Again.seat, PlayerSeat.p1);
    expect(p1Again.emote, MatchEmote.wellPlayed);
  });

  test('oversize WS payloads (ASCII and multi-byte UTF-8) are rejected without crashing', () async {
    final server = await openCorsairServer(postgres, maxInboundBytes: 128);
    final (matchId, p1, _, _) = await _setupMatch(server, 'Size');

    final ws = await p1.connectMatch(matchId);
    final inbox = _WsInbox(ws);
    addTearDown(() async {
      await inbox.close();
      await ws.close();
    });
    await inbox.nextOfType<MatchSnapshotMessage>();

    // ASCII oversize payload.
    ws.add('x' * 129);
    final rejAscii = await inbox.nextOfType<MatchActionRejectedMessage>();
    expect(rejAscii.message, contains('maximum allowed size'));

    // Multi-byte UTF-8 payload with fewer than 128 UTF-16 code units but > 128 bytes.
    final emojiPayload = '{"type":"ping","pad":"${'🚢' * 30}"}';
    expect(emojiPayload.length, lessThan(128));
    expect(utf8.encode(emojiPayload).length, greaterThan(128));
    ws.add(emojiPayload);
    final rejUtf8 = await inbox.nextOfType<MatchActionRejectedMessage>();
    expect(rejUtf8.message, contains('maximum allowed size'));

    // Connection remains healthy afterwards.
    ws.add(jsonEncode(const PingMatchMessage().toJson()));
    await inbox.nextOfType<MatchPongMessage>();
  });

  test('message flood is rate-limited per peer and recovers after window', () async {
    var now = DateTime.utc(2026, 12, 25, 13);
    final server = await openCorsairServer(
      postgres,
      maxMessagesPerWindow: 3,
      clock: () => now,
    );
    final (matchId, p1, p2, _) = await _setupMatch(server, 'Rate');

    final ws1 = await p1.connectMatch(matchId);
    final ws2 = await p2.connectMatch(matchId);
    final in1 = _WsInbox(ws1);
    final in2 = _WsInbox(ws2);
    addTearDown(() async {
      await Future.wait([in1.close(), in2.close()]);
      await Future.wait([ws1.close(), ws2.close()]);
    });
    await Future.wait([
      in1.nextOfType<MatchSnapshotMessage>(),
      in2.nextOfType<MatchSnapshotMessage>(),
    ]);

    // First 3 pings succeed.
    for (var i = 0; i < 3; i++) {
      ws1.add(jsonEncode(const PingMatchMessage().toJson()));
      await in1.nextOfType<MatchPongMessage>();
    }

    // Next 3 pings trigger exactly one rate-limit rejection (no amplification).
    for (var i = 0; i < 3; i++) {
      ws1.add(jsonEncode(const PingMatchMessage().toJson()));
    }
    final limited = await in1.nextOfType<MatchActionRejectedMessage>();
    expect(limited.message, contains('Rate limit'));
    await in1.expectNoMessage();

    // P2 is unaffected by P1's rate limit.
    ws2.add(jsonEncode(const PingMatchMessage().toJson()));
    await in2.nextOfType<MatchPongMessage>();

    // After the window advances, P1 can send messages again.
    now = now.add(const Duration(seconds: 5));
    ws1.add(jsonEncode(const PingMatchMessage().toJson()));
    await in1.nextOfType<MatchPongMessage>();
  });

  test('who comes back learns that the other one is away', () async {
    var now = DateTime.utc(2026, 12, 29, 9);
    final server = await openCorsairServer(postgres, clock: () => now);
    final (matchId, p1, p2, _) = await _setupMatch(server, 'Away');
    final ws2 = await p2.connectMatch(matchId);
    final in2 = _WsInbox(ws2);
    await in2.nextOfType<MatchSnapshotMessage>();
    final before = await p1.connectMatch(matchId);
    await before.close();
    while ((await in2.nextOfType<MatchPresenceMessage>()).connected) {}

    now = now.add(const Duration(seconds: 30));
    await in2.close();
    await ws2.close();
    final ws = await p2.connectMatch(matchId);
    final inbox = _WsInbox(ws);
    addTearDown(() async {
      await inbox.close();
      await ws.close();
    });
    final snapshot = await inbox.nextOfType<MatchSnapshotMessage>();
    expect(snapshot.p1Connected, isFalse);
    final away = await inbox.nextOfType<MatchPresenceMessage>();
    expect((away.seat, away.connected), (PlayerSeat.p1, false));
    expect(away.reconnectRemainingMs, 60000);
  });

  test('who is removed loses an open match, and nobody else does', () async {
    final server = await openCorsairServer(
      postgres,
      sessionCheck: const Duration(milliseconds: 100),
    );
    final (matchId, p1, p2, spectator) = await _setupMatch(server, 'Gone');
    final ws1 = await p1.connectMatch(matchId);
    final ws2 = await p2.connectMatch(matchId);
    final wsSpec = await spectator.connectMatch(matchId);
    final in1 = _WsInbox(ws1);
    final in2 = _WsInbox(ws2);
    final inSpec = _WsInbox(wsSpec);
    addTearDown(() async {
      await in1.close();
      await in2.close();
      await inSpec.close();
      await ws1.close();
      await ws2.close();
      await wsSpec.close();
    });
    // Several checks pass, and those who are signed in stay.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect((ws1.closeCode, ws2.closeCode), (null, null));

    expect((await server.database.access.remove('GoneP1')).isOk, isTrue);
    await in1.ended;
    expect((ws1.closeCode, ws1.closeReason), (4401, 'Signed out.'));
    await expectLater(
      p1.connectMatch(matchId),
      throwsA(isA<WebSocketException>()),
    );
    MatchPresenceMessage presence;
    do {
      presence = await in2.nextOfType<MatchPresenceMessage>();
    } while (presence.connected);
    expect(presence.seat, PlayerSeat.p1);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect((ws2.closeCode, wsSpec.closeCode), (null, null));
  });
}
