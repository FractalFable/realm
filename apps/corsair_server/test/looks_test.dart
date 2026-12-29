import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

/// Somebody at a table.
class _Guest(final WebSocket _socket) {
  late final StreamIterator<String> _messages = StreamIterator(
    _socket.cast<String>(),
  );

  void send(MatchClientMessage message) => sendRaw(message.toJson());
  void sendRaw(Map<String, Object?> json) => _socket.add(jsonEncode(json));
  Future<void> leave() => _socket.close();

  /// Everything up to the answer to a ping.
  Future<List<MatchServerMessage>> rest() async {
    send(const PingMatchMessage());
    final all = <MatchServerMessage>[];
    while (await _messages.moveNext().timeout(const Duration(seconds: 10))) {
      final message = MatchServerMessage.fromJson(
        jsonDecode(_messages.current) as Map<String, Object?>,
      );
      if (message is MatchPongMessage) return all;
      all.add(message);
    }
    fail('The connection closed.');
  }

  /// The looks in everything that has come meanwhile.
  Future<List<Map<PlayerSeat, MatchLook>>> looks() async => [
    for (final message in await rest())
      if (message is MatchLooksMessage) message.looks,
  ];
}

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  const waves = MatchLook(
    mat: MatchDesign(pattern: 'waves', color: 'ocean'),
    arrow: 'fire',
  );
  const stars = MatchLook(
    sleeve: MatchDesign(pattern: 'stars', color: 'rose'),
  );

  test('everybody at the table sees the look of each player', () async {
    final server = await openCorsairServer(postgres);
    final browsers = <TestBrowser>[];
    for (final name in ['Red', 'Blue', 'Green']) {
      final (browser, _) = await registerTestPlayer(
        server,
        email: '${name.toLowerCase()}@example.com',
        handle: '${name}Captain',
      );
      browsers.add(browser);
    }
    final [red, blue, green] = browsers;
    final room = (await red.call(
      createRoom,
      CreateRoomRequest(
        title: 'Room',
        visibility: .publicRoom,
        deckId: (await saveStarterDeck(red)).id,
      ),
    )).valueOrNull!;
    final matchId = (await blue.call(
      joinRoom,
      JoinRoomRequest(
        code: room.code,
        deckId: (await saveStarterDeck(blue, color: .blue)).id,
      ),
    )).valueOrNull!.matchId!;
    Future<_Guest> sit(TestBrowser browser) async {
      final socket = await browser.connectMatch(matchId);
      addTearDown(socket.close);
      return _Guest(socket);
    }

    // It comes before the table, so that nobody sees another look first.
    final one = await sit(red);
    final first = await one.rest();
    expect(first.first, isA<MatchLooksMessage>());
    expect((first.first as MatchLooksMessage).looks, isEmpty);
    one.send(const SetMatchLookMessage(look: waves));
    expect(await one.looks(), [
      {PlayerSeat.p1: waves},
    ]);

    // Who comes later sees it at once.
    final two = await sit(blue);
    expect(await two.looks(), [
      {PlayerSeat.p1: waves},
    ]);
    two.send(const SetMatchLookMessage(look: stars));
    const both = {PlayerSeat.p1: waves, PlayerSeat.p2: stars};
    expect(await two.looks(), [both]);
    expect(await one.looks(), [both]);

    // Saying the same again tells nobody anything.
    two.send(const SetMatchLookMessage(look: stars));
    expect(await two.looks(), isEmpty);
    expect(await one.looks(), isEmpty);

    // Who only watches sees both, and has no side of their own.
    final watcher = await sit(green);
    expect(await watcher.looks(), [both]);
    watcher.send(const SetMatchLookMessage(look: waves));
    expect(await watcher.looks(), isEmpty);
    expect(await one.looks(), isEmpty);

    // A text in place of a name reaches nobody.
    two.sendRaw({
      'type': 'look',
      'look': {'arrow': 'you will lose'},
    });
    expect((await two.rest()).single, isA<MatchActionRejectedMessage>());
    expect(await one.looks(), isEmpty);

    // It is still there for a player who comes back.
    await one.leave();
    final again = await sit(red);
    expect(await again.looks(), [both]);
  });
}
