import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

String _line(OnlinePlayerDto player) => [
  '${player.handle}${player.isYou ? '*' : ''}:',
  player.place.name,
  ?player.opponentHandle,
].join(' ');

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  var players = 0;
  Future<TestBrowser> player(RunningCorsairServer server, String handle) async {
    final (browser, _) = await registerTestPlayer(
      server,
      email: 'online-${players++}@example.com',
      handle: handle,
    );
    return browser;
  }

  /// Each player as one line, such as `Ana: lobby`.
  Future<List<String>> online(TestBrowser browser) async => [
    for (final player in (await browser.call(
      listOnlinePlayers,
      const EmptyPayload(),
    )).valueOrNull!.players)
      _line(player),
  ];

  /// Until the server has read what was sent, or noticed who has left.
  Future<void> becomes(TestBrowser browser, List<String> expected) async {
    var now = <String>[];
    for (var tries = 0; tries < 100; tries++) {
      now = await online(browser);
      if ('$now' == '$expected') return;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(now, expected);
  }

  void say(WebSocket socket, PlayerPlace place) =>
      socket.add(jsonEncode(PlayerPlaceMessage(place).toJson()));

  test('everybody who is connected is in the list, with their place', () async {
    final server = await openCorsairServer(postgres);
    final ana = await player(server, 'Ana');
    final ben = await player(server, 'ben');
    final cleo = await player(server, 'Cleo');
    expect(await online(ana), isEmpty, reason: 'nobody has connected');

    final anas = await ana.connectLive();
    final bens = await ben.connectLive();
    final cleos = await cleo.connectLive();
    final heard = <String>[];
    anas.listen(
      (text) => heard.add(
        LiveEvent.fromJson(jsonDecode(text as String) as Map<String, Object?>)
            .type,
      ),
    );
    await becomes(cleo, ['Cleo*: other', 'Ana: other', 'ben: other']);

    say(anas, .lobby);
    say(bens, .voyage);
    await becomes(ana, ['Ana*: lobby', 'ben: voyage', 'Cleo: other']);

    // None of this means anything, and none of it breaks the connection.
    ['?', '[]', '{}', '{"place":"moon"}', '{"place":7}'].forEach(bens.add);
    bens
      ..add(jsonEncode({'place': 'arena', 'more': 'x' * 300}))
      ..add([1, 2, 3]);
    say(bens, .decks);
    await becomes(ana, ['Ana*: lobby', 'ben: decks', 'Cleo: other']);

    await Future<void>.delayed(const Duration(milliseconds: 400));
    heard.clear();
    await cleos.close();
    await becomes(ana, ['Ana*: lobby', 'ben: decks']);
    for (var tries = 0; heard.isEmpty && tries < 100; tries++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(heard, [CorsairLiveEvents.playersChanged]);
  });

  test(
    'somebody with two devices is there once, until both are gone',
    () async {
      final server = await openCorsairServer(postgres);
      final ana = await player(server, 'Ana');
      final phone = await ana.connectLive();
      final desk = await ana.connectLive();
      say(desk, .decks);
      await becomes(ana, ['Ana*: decks']);
      say(phone, .arena);
      await becomes(ana, ['Ana*: arena']);
      await phone.close();
      await becomes(ana, ['Ana*: decks']);
      await desk.close();
      await becomes(ana, []);
    },
  );

  test('says who plays whom, but only while they are at the table', () async {
    final server = await openCorsairServer(postgres);
    final ana = await player(server, 'Ana');
    final ben = await player(server, 'Ben');
    final cleo = await player(server, 'Cleo');
    for (final browser in [ana, ben]) {
      final deck = await saveStarterDeck(browser);
      await browser.call(
        enqueueMatchmaking,
        EnqueueMatchmakingRequest(mode: .casual, deckId: deck.id),
      );
    }
    final match = (await ana.call(
      getMyActiveMatch,
      const EmptyPayload(),
    )).valueOrNull!.match!;

    final anas = await ana.connectLive();
    say(anas, .table);
    say(await ben.connectLive(), .lobby);
    say(await cleo.connectLive(), .table); // To watch.
    await becomes(cleo, ['Cleo*: table', 'Ana: table Ben', 'Ben: lobby']);

    await ana.call(giveUpMatch, GiveUpMatchRequest(matchId: match.matchId));
    await becomes(cleo, ['Cleo*: table', 'Ana: table', 'Ben: lobby']);
  });

  test('somebody who was removed is not online any more', () async {
    final server = await openCorsairServer(
      postgres,
      sessionCheck: const Duration(milliseconds: 50),
    );
    final ana = await player(server, 'Ana');
    final ben = await player(server, 'Ben');
    say(await ana.connectLive(), .lobby);
    final bens = await ben.connectLive();
    await becomes(ana, ['Ana*: lobby', 'Ben: other']);
    expect((await server.database.access.remove('Ben')).isOk, isTrue);
    await becomes(ana, ['Ana*: lobby']);
    // Nor does what their device still says bring them back.
    say(bens, .lobby);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(await online(ana), ['Ana*: lobby']);
  });
}
