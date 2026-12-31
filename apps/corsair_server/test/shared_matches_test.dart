import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_server/corsair_server.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

const _id = 'shared-abcdefgh01234567';

/// The match that is shared under [_id].
const _match1 = 'shared-1111111111111111';

/// One end of a WebSocket, with all that came.
final class _Line {
  _Line(this.socket) {
    socket.cast<String>().listen(
      (text) => _came.add(jsonDecode(text) as Map<String, Object?>),
      onDone: () {
        isClosed = true;
        unawaited(_came.close());
      },
    );
  }

  final WebSocket socket;
  final _came = StreamController<Map<String, Object?>>();
  late final _next = StreamIterator(_came.stream);
  bool isClosed = false;

  Future<Map<String, Object?>> next() async {
    expect(
      await _next.moveNext().timeout(const Duration(seconds: 5)),
      isTrue,
      reason: 'The connection has ended.',
    );
    return _next.current;
  }

  Future<void> ended() async {
    while (await _next.moveNext().timeout(const Duration(seconds: 5))) {}
  }

  Future<int> watchers() async => WatchersMessage.fromJson(await next()).count;

  Future<MatchServerMessage> message() async =>
      MatchServerMessage.fromJson(await next());

  void share(ShareMessage message) => socket.add(jsonEncode(message.toJson()));
}

GameState _match() {
  final engine = GameEngine(buildDefaultCorsairCatalog());
  final start = engine
      .createMatch(
        matchId: 'solo_1',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 7,
      )
      .valueOrNull!;
  // The hands come once it is known who begins.
  return engine
      .applyAction(
        start,
        start.waitsFor!,
        const ChooseTurnOrderAction(goFirst: true),
      )
      .valueOrNull!;
}

ShareTableMessage _table([String matchId = _match1]) => ShareTableMessage(
  projectGameState(_match(), .p1).overTheShoulder(matchId: matchId),
);

ShareSetupMessage _setup({
  SharedMatchMode mode = .voyage,
  String opponent = 'Captain Bot',
  String matchId = _match1,
}) => ShareSetupMessage(
  SharedMatchSetup(
    matchId: matchId,
    mode: mode,
    opponentHandle: opponent,
    treasures: const {
      .p1: [Treasure(id: 'map', name: 'Old Map', text: 'It helps.')],
    },
  ),
);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  var players = 0;
  Future<TestBrowser> player(RunningCorsairServer server, String handle) async {
    final (browser, _) = await registerTestPlayer(
      server,
      email: 'shared-${players++}@example.com',
      handle: handle,
    );
    return browser;
  }

  Future<_Line> share(TestBrowser browser, [String id = _id]) async =>
      _Line(await browser.connectShare(id));
  Future<_Line> watch(TestBrowser browser, [String id = _id]) async =>
      _Line(await browser.connectMatch(id));
  Future<List<LiveMatchSummaryDto>> live(TestBrowser browser) async =>
      (await browser.call(
        listLiveMatches,
        const EmptyPayload(),
      )).valueOrNull!.matches;

  /// Until the server has read what was sent before.
  Future<List<LiveMatchSummaryDto>> liveOnce(
    TestBrowser browser,
    bool Function(List<LiveMatchSummaryDto> matches) test,
  ) async {
    for (var tries = 0; tries < 100; tries++) {
      final matches = await live(browser);
      if (test(matches)) return matches;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    fail('The list did not get there: ${await live(browser)}');
  }

  test('a match on a device is in the list of others, who see its table and '
      'the hand of the player only', () async {
    final server = await openCorsairServer(postgres);
    final ana = await player(server, 'Ana');
    final ben = await player(server, 'Ben');

    final device = await share(ana);
    expect(await device.watchers(), 0);
    expect(await live(ben), isEmpty, reason: 'Nothing is known of it yet.');
    device
      ..share(_setup())
      ..share(const ShareProgressMessage(12));

    final match = (await liveOnce(
      ben,
      (all) => all.firstOrNull?.actionCount == 12,
    )).single;
    expect(match.matchId, _id);
    expect(match.mode, 'voyage');
    expect(match.p1Handle, 'Ana');
    expect(match.p2Handle, 'Captain Bot');
    expect(await live(ana), isEmpty, reason: 'It is her own.');

    final setup = (await ben.call(
      getSharedMatch,
      const GetSharedMatchRequest(matchId: _id),
    )).valueOrNull!;
    expect(setup.treasures[PlayerSeat.p1]!.single.name, 'Old Map');

    final ws = await watch(ben);
    expect(await device.watchers(), 1);
    device.share(_table());
    final seen = await ws.message() as MatchSnapshotMessage;
    expect(seen.p1Handle, 'Ana');
    expect(seen.p2Handle, 'Captain Bot');
    expect(seen.state.viewer, ViewerRole.spectator);
    expect(seen.state.p1.visibleHand, isNotEmpty);
    expect(seen.state.p2.visibleHand, isNull);

    // Somebody who comes later does not wait for the next move.
    final cleo = await watch(await player(server, 'Cleo'));
    expect(await cleo.message(), isA<MatchSnapshotMessage>());
    expect(await device.watchers(), 2);

    await ws.socket.close();
    expect(await device.watchers(), 1);
  });

  test('those who watch hear of the end, and have no say before', () async {
    var now = DateTime.utc(2026);
    final hub = SharedMatchHub(
      findHandles: (ids) async => {for (final id in ids) id: 'Ana'},
      clock: () => now,
    );
    final server = await openCorsairServer(postgres, sharedMatches: hub);
    final ana = await player(server, 'Ana2');
    final ben = await player(server, 'Ben2');
    final device = await share(ana);
    await device.watchers();
    device.share(_setup());
    await liveOnce(ben, (all) => all.isNotEmpty);
    final ws = await watch(ben);
    expect(await device.watchers(), 1);

    ws.socket
      ..add('nonsense')
      ..add(
        jsonEncode(
          const SubmitMatchActionMessage(
            expectedSequence: 0,
            action: MulliganAction(keepHand: true),
          ).toJson(),
        ),
      )
      ..add(jsonEncode(_table().toJson()))
      ..add(jsonEncode(const PingMatchMessage().toJson()));
    expect(await ws.message(), isA<MatchPongMessage>());

    device.share(const ShareEndMessage());
    expect(await ws.message(), isA<MatchClosedMessage>());
    await ws.ended();
    await device.ended();
    expect(await live(ben), isEmpty);
    expect(
      (await ben.call(
        getSharedMatch,
        const GetSharedMatchRequest(matchId: _id),
      )).errorOrNull?.code,
      ApiErrorCode.notFound,
    );
    // Somebody who comes too late hears the same, not a refusal.
    now = now.add(const Duration(minutes: 2));
    expect(await (await watch(ben)).message(), isA<MatchClosedMessage>());
  });

  test('a device can lose its connection and come back', () async {
    final server = await openCorsairServer(postgres);
    final ana = await player(server, 'Ana3');
    final ben = await player(server, 'Ben3');
    final device = await share(ana);
    await device.watchers();
    device.share(_setup());
    await liveOnce(ben, (all) => all.isNotEmpty);
    final ws = await watch(ben);
    expect(await device.watchers(), 1);

    device.share(const ShareProgressMessage(9));
    final before = (await liveOnce(
      ben,
      (all) => all.single.actionCount == 9,
    )).single;

    await device.socket.close();
    final again = await share(ana);
    expect(await again.watchers(), 1, reason: 'Ben is still there.');
    again
      ..share(_setup())
      ..share(const ShareProgressMessage(10));
    final after = (await liveOnce(
      ben,
      (all) => all.single.actionCount == 10,
    )).single;
    expect(after.startedAt, before.startedAt, reason: 'It is the same match.');
    again.share(_table());
    expect(await ws.message(), isA<MatchSnapshotMessage>());

    // The next match at the same table. Whoever comes now does not get the
    // table of the last one, not even if the device still sends it.
    const next = 'shared-2222222222222222';
    again
      ..share(_setup(matchId: next, mode: .arena))
      ..share(_table());
    final started = (await liveOnce(
      ben,
      (all) => all.single.mode == 'arena',
    )).single;
    expect(started.actionCount, 0);
    expect(started.startedAt.isAfter(before.startedAt), isTrue);
    final cleo = await watch(await player(server, 'Cleo3'));
    expect(await again.watchers(), 2);
    again.share(_table(next));
    for (final line in [ws, cleo]) {
      final seen = await line.message() as MatchSnapshotMessage;
      expect(seen.state.matchId, next);
    }
  });

  test('who comes while the device is asleep gets its last table, unless the '
      'match went on', () async {
    final server = await openCorsairServer(postgres);
    final ana = await player(server, 'Ana4');
    final ben = await player(server, 'Ben4');
    final device = await share(ana);
    final table = _table();
    device
      ..share(_setup())
      ..share(table);
    final sequence = table.state.sequence;
    await liveOnce(ben, (all) => all.singleOrNull?.actionCount == sequence);
    // From here on, the device says nothing.
    for (var visit = 0; visit < 2; visit++) {
      final ws = await watch(ben);
      final seen = await ws.message() as MatchSnapshotMessage;
      expect(seen.state.sequence, sequence);
      await ws.socket.close();
    }

    device.share(ShareProgressMessage(sequence + 1));
    await liveOnce(ben, (all) => all.single.actionCount == sequence + 1);
    final ws = await watch(ben);
    ws.socket.add(jsonEncode(const PingMatchMessage().toJson()));
    expect(await ws.message(), isA<MatchPongMessage>(), reason: 'It is old.');
  });

  test(
    'after a start of the server, those who watch wait for the device',
    () async {
      var now = DateTime.utc(2026);
      final server = await openCorsairServer(
        postgres,
        sharedMatches: SharedMatchHub(
          findHandles: (ids) async => {for (final id in ids) id: 'Ana'},
          clock: () => now,
        ),
      );
      final ana = await player(server, 'Ana9');
      final ben = await player(server, 'Ben9');
      // Refused, which makes the table try again.
      await expectLater(watch(ben), throwsA(isA<WebSocketException>()));
      final device = await share(ana);
      await device.watchers();
      await expectLater(watch(ben), throwsA(isA<WebSocketException>()));
      device.share(_setup());
      await liveOnce(ben, (all) => all.isNotEmpty);
      final ws = await watch(ben);
      expect(await device.watchers(), 1);
      device.share(_table());
      expect(await ws.message(), isA<MatchSnapshotMessage>());
      // Later, a match that nobody knows is over.
      now = now.add(const Duration(minutes: 2));
      final other = await watch(ben, newSharedMatchId());
      expect(await other.message(), isA<MatchClosedMessage>());
    },
  );

  test('one player cannot take all places, and counts once', () async {
    final hub = SharedMatchHub(
      findHandles: (ids) async => {for (final id in ids) id: 'Ana'},
      maxWatchers: 3,
      maxWatchesPerAccount: 2,
    );
    final server = await openCorsairServer(postgres, sharedMatches: hub);
    final ana = await player(server, 'Ana10');
    final ben = await player(server, 'Ben10');
    final cleo = await player(server, 'Cleo10');
    final device = await share(ana);
    await device.watchers();
    device.share(_setup());
    await liveOnce(ben, (all) => all.isNotEmpty);

    /// How many of [count] that come at the same time can stay.
    Future<int> crowd(TestBrowser browser, int count) async {
      final lines = await Future.wait([
        for (var i = 0; i < count; i++)
          watch(browser).then<_Line?>((line) => line, onError: (_) => null),
      ]);
      for (final line in lines.nonNulls) {
        line.socket.add(jsonEncode(const PingMatchMessage().toJson()));
      }
      var stay = 0;
      for (final line in lines.nonNulls) {
        try {
          if (await line.message() is MatchPongMessage) stay++;
        } on TestFailure {
          expect(line.socket.closeCode, 1013);
        }
      }
      return stay;
    }

    expect(await crowd(ben, 6), 2);
    expect(await device.watchers(), 1);
    expect(await crowd(cleo, 6), 1);
    expect(await device.watchers(), 1, reason: 'Said for each of the two.');
    expect(await device.watchers(), 2);
  });

  test('a device that stays away ends its match', () async {
    final hub = SharedMatchHub(
      findHandles: (ids) async => {for (final id in ids) id: 'Ana'},
      grace: const Duration(milliseconds: 50),
    );
    final server = await openCorsairServer(postgres, sharedMatches: hub);
    final ana = await player(server, 'Ana4');
    final ben = await player(server, 'Ben4');
    final device = await share(ana);
    await device.watchers();
    device.share(_setup());
    await liveOnce(ben, (all) => all.isNotEmpty);
    final ws = await watch(ben);
    await device.watchers();
    await device.socket.close();
    expect(await ws.message(), isA<MatchClosedMessage>());
    expect(await live(ben), isEmpty);
  });

  test('nobody shares under the match of somebody else, or too many', () async {
    final server = await openCorsairServer(postgres);
    final ana = await player(server, 'Ana5');
    final ben = await player(server, 'Ben5');
    await (await share(ana)).watchers();
    await expectLater(share(ben), throwsA(isA<WebSocketException>()));
    await expectLater(share(ben, 'solo_1'), throwsA(isA<WebSocketException>()));
    await expectLater(
      share(server.openBrowser(), newSharedMatchId()),
      throwsA(isA<WebSocketException>()),
    );
    await expectLater(
      ana.connectShare(newSharedMatchId(), site: 'cross-site'),
      throwsA(isA<WebSocketException>()),
    );
    for (var more = 0; more < 3; more++) {
      await (await share(ana, newSharedMatchId())).watchers();
    }
    await expectLater(
      share(ana, newSharedMatchId()),
      throwsA(isA<WebSocketException>()),
    );
  });

  test(
    'a table that would let others play, or that is broken, is dropped',
    () async {
      final server = await openCorsairServer(postgres);
      final ana = await player(server, 'Ana6');
      final ben = await player(server, 'Ben6');
      final device = await share(ana);
      await device.watchers();
      device.share(_setup());
      await liveOnce(ben, (all) => all.isNotEmpty);
      final ws = await watch(ben);
      await device.watchers();
      device
        ..share(ShareTableMessage(projectGameState(_match(), .p1)))
        ..share(_table('solo_7'))
        ..socket.add('{"type":"table","state":{}}')
        ..socket.add('{"type":"setup","setup":{"mode":"chess"}}')
        ..share(_table());
      final first = await ws.message() as MatchSnapshotMessage;
      expect(first.state.viewer, ViewerRole.spectator);
      expect(first.state.matchId, _match1);
    },
  );

  test('the lobby of others hears that the list has changed', () async {
    final server = await openCorsairServer(postgres);
    final ana = await player(server, 'Ana7');
    final ben = await player(server, 'Ben7');
    final lobby = _Line(await ben.connectLive());
    final device = await share(ana);
    await device.watchers();
    Future<void> changed() async {
      while ((await lobby.next())['type'] != CorsairLiveEvents.roomsChanged) {}
    }

    device.share(_setup());
    await changed();
    device.share(const ShareEndMessage());
    await changed();
  });

  test('whoever is removed no longer shares or watches', () async {
    final server = await openCorsairServer(
      postgres,
      sessionCheck: const Duration(milliseconds: 50),
    );
    final ana = await player(server, 'Ana8');
    final ben = await player(server, 'Ben8');
    final device = await share(ana);
    await device.watchers();
    device.share(_setup());
    await liveOnce(ben, (all) => all.isNotEmpty);
    final ws = await watch(ben);
    await device.watchers();
    await ben.call(signOut, const EmptyPayload());
    await ws.ended();
    expect(ws.socket.closeCode, 4401);
    await ana.call(signOut, const EmptyPayload());
    await device.ended();
    expect(device.socket.closeCode, 4401);
  });
}
