import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_server/src/live/picture_size.dart';
import 'package:realm_protocol/realm_protocol.dart';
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

  late RunningCorsairServer server;
  late TestBrowser red;
  late TestBrowser blue;
  late TestBrowser green;
  late String matchId;

  setUp(() async {
    server = await openCorsairServer(postgres);
    final browsers = <TestBrowser>[];
    for (final name in ['Red', 'Blue', 'Green']) {
      final (browser, _) = await registerTestPlayer(
        server,
        email: '${name.toLowerCase()}@example.com',
        handle: '${name}Captain',
      );
      browsers.add(browser);
    }
    [red, blue, green] = browsers;
  });

  Future<void> startRoom({bool allowSpectators = true}) async {
    final room = (await red.call(
      createRoom,
      CreateRoomRequest(
        title: 'Room',
        visibility: .publicRoom,
        deckId: (await saveStarterDeck(red)).id,
        allowSpectators: allowSpectators,
      ),
    )).valueOrNull!;
    matchId = (await blue.call(
      joinRoom,
      JoinRoomRequest(
        code: room.code,
        deckId: (await saveStarterDeck(blue, color: .blue)).id,
      ),
    )).valueOrNull!.matchId!;
  }

  Future<_Guest> sit(TestBrowser browser) async {
    final socket = await browser.connectMatch(matchId);
    addTearDown(socket.close);
    return _Guest(socket);
  }

  test('everybody at the table sees the look of each player', () async {
    await startRoom();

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

  /// The first bytes of a PNG file, which say how large the picture is.
  Uint8List png(int width, int height, {int length = 64}) {
    final file = Uint8List(length);
    ByteData.sublistView(file)
      ..setUint32(0, 0x89504E47)
      ..setUint32(4, 0x0D0A1A0A)
      ..setUint32(8, 13)
      ..setUint32(12, 0x49484452)
      ..setUint32(16, width)
      ..setUint32(20, height);
    return file;
  }

  Future<ApiErrorCode?> give(
    TestBrowser browser,
    String id,
    Uint8List file, {
    MatchPictureKind kind = .mat,
  }) async => (await browser.call(
    setMatchPicture,
    SetMatchPictureRequest(matchId: matchId, kind: kind, id: id, file: file),
  )).errorOrNull?.code;

  Future<Uint8List?> fetch(
    TestBrowser browser,
    String id, {
    PlayerSeat seat = .p1,
    MatchPictureKind kind = .mat,
  }) async => (await browser.call(
    getMatchPicture,
    GetMatchPictureRequest(matchId: matchId, seat: seat, kind: kind, id: id),
  )).valueOrNull?.file;

  const shown = MatchLook(matPicture: MatchPicture(id: 'a', zoom: 2));

  test('an own picture is there for those at the table, while somebody is '
      'there', () async {
    await startRoom(allowSpectators: false);
    // Nobody sits there yet.
    expect(await give(red, 'a', png(10, 5)), ApiErrorCode.notFound);

    final one = await sit(red);
    final two = await sit(blue);
    await one.rest();
    await two.rest();
    // A look cannot name one that is not there.
    one.send(const SetMatchLookMessage(look: shown));
    expect(await one.looks(), [
      {PlayerSeat.p1: const MatchLook()},
    ]);

    // As large as one can be.
    final file = png(2048, 2048, length: MatchPictureKind.mat.maxBytes);
    expect(await give(red, 'a', file), isNull);
    one.send(const SetMatchLookMessage(look: shown));
    expect(await one.looks(), [
      {PlayerSeat.p1: shown},
    ]);
    expect((await two.looks()).last, {PlayerSeat.p1: shown});
    expect(await fetch(blue, 'a'), file);
    expect(await fetch(blue, 'b'), isNull);
    expect(await fetch(blue, 'a', seat: .p2), isNull);
    expect(await fetch(blue, 'a', kind: .sleeve), isNull);

    // Somebody else can neither see it nor give one.
    expect(await fetch(green, 'a'), isNull);
    expect(await give(green, 'a', png(10, 5)), ApiErrorCode.notFound);

    // Each player has their own, also with the same name.
    final other = png(10, 5);
    expect(await give(blue, 'a', other), isNull);
    expect(await fetch(red, 'a', seat: .p2), other);
    expect(await fetch(blue, 'a'), file);

    // The next one takes its place.
    expect(await give(red, 'c', other), isNull);
    expect(await fetch(blue, 'a'), isNull);
    expect(await fetch(blue, 'c'), other);
  });

  test('those who may watch see it, but give none', () async {
    await startRoom();
    final one = await sit(red);
    await one.rest();
    final watcher = await sit(green);
    await watcher.rest();
    expect(await give(red, 'a', png(10, 5)), isNull);
    expect(await fetch(green, 'a'), png(10, 5));
    expect(await give(green, 'a', png(10, 5)), ApiErrorCode.notFound);
  });

  test('nobody can give pictures without end, or after the match', () async {
    await startRoom();
    final one = await sit(red);
    await one.rest();
    for (var i = 0; i < 30; i++) {
      expect(await give(red, 'a', png(10, 5)), isNull);
    }
    expect(await give(red, 'a', png(10, 5)), ApiErrorCode.rateLimited);
    final two = await sit(blue);
    await two.rest();
    final state = server.database.matches.cachedMatch(matchId)!.state;
    (state.waitsFor == .p1 ? one : two).send(
      SubmitMatchActionMessage(
        expectedSequence: state.sequence,
        action: const ConcedeAction(),
      ),
    );
    await one.rest();
    await two.rest();
    expect(await give(blue, 'b', png(10, 5)), ApiErrorCode.notFound);
    // The table still looks the same.
    expect(await fetch(blue, 'a'), png(10, 5));
  });

  test('only the newest match of a player keeps their pictures', () async {
    await startRoom();
    final old = matchId;
    final one = await sit(red);
    final two = await sit(blue);
    await one.rest();
    await two.rest();
    expect(await give(red, 'a', png(10, 5)), isNull);
    expect(await give(blue, 'b', png(10, 5)), isNull);
    // Both stay at the table of a match that is given up.
    await red.call(giveUpMatch, GiveUpMatchRequest(matchId: old));
    expect(await give(red, 'a', png(10, 5)), ApiErrorCode.notFound);
    expect(await fetch(blue, 'a'), png(10, 5));

    await startRoom();
    expect(matchId, isNot(old));
    await (await sit(red)).rest();
    expect(await give(red, 'c', png(10, 5)), isNull);
    expect(await fetch(blue, 'c'), png(10, 5));
    matchId = old;
    expect(await fetch(blue, 'a'), isNull);
    // Those of the other player are still there.
    expect(await fetch(red, 'b', seat: .p2), png(10, 5));
  });

  test('what is no picture, or too large, is refused', () async {
    await startRoom();
    final one = await sit(red);
    await one.rest();
    for (final (kind, file) in [
      (MatchPictureKind.mat, Uint8List(0)),
      (MatchPictureKind.mat, utf8.encode('<svg onload="alert(1)"></svg>')),
      (MatchPictureKind.mat, png(2049, 10)),
      (MatchPictureKind.mat, png(10, 100000)),
      (MatchPictureKind.mat, png(0, 10)),
      (
        MatchPictureKind.mat,
        png(10, 10, length: MatchPictureKind.mat.maxBytes + 1),
      ),
      (
        MatchPictureKind.sleeve,
        png(10, 10, length: MatchPictureKind.sleeve.maxBytes + 1),
      ),
    ]) {
      expect(await give(red, 'a', file, kind: kind), ApiErrorCode.badRequest);
    }
    expect(await fetch(red, 'a'), isNull);
  });

  test('the size of a picture is read from its file', () {
    expect(pictureSize(png(1920, 800)), (width: 1920, height: 800));
    Uint8List jpeg(List<int> parts) =>
        Uint8List.fromList([0xFF, 0xD8, ...parts]);
    const size = [0xFF, 0xC0, 0, 11, 8, 3, 32, 7, 128, 1, 1, 0x11, 0];
    expect(pictureSize(jpeg(size)), (width: 1920, height: 800));
    // After a part about something else, and what only fills up.
    expect(pictureSize(jpeg([0xFF, 0xE0, 0, 4, 1, 2, 0xFF, ...size])), (
      width: 1920,
      height: 800,
    ));
    // Progressive.
    expect(pictureSize(jpeg([0xFF, 0xC2, ...size.skip(2)]))?.width, 1920);
    for (final broken in [
      // A size that a reader finds only if it skips the real one.
      for (final part in [0x00, 0x01, 0xD0, 0xD8, 0xD9])
        jpeg([0xFF, part, 0, 13, ...size.skip(2), ...size]),
      Uint8List(0),
      jpeg([]),
      jpeg(size.take(6).toList()),
      jpeg([0xFF, 0xE0, 0xFF, 0xFF]),
      jpeg([0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0]),
      Uint8List.sublistView(png(10, 10), 0, 20),
    ]) {
      expect(pictureSize(broken), isNull);
    }
  });
}
