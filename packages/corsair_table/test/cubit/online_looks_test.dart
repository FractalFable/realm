import 'dart:async';
import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

/// What the players of an online match tell each other about their looks.
void main() {
  final catalog = buildStarterCatalog();
  final match = GameEngine(catalog)
      .createMatch(
        matchId: 'm',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 5,
      )
      .valueOrNull!;
  late FakeMatchSessionRepository server;
  late PlayerLooks looks;
  late FakeMatchPictureRepository pictures;
  late TableCubit table;

  setUp(() {
    server = FakeMatchSessionRepository();
    addTearDown(server.dispose);
    pictures = FakeMatchPictureRepository();
    looks = PlayerLooks(MemoryAppStorage(), files: FakePictureFiles())
      ..look = const PlayerLook(
        mine: SideLook(
          mat: DrawnDesign(.waves, .rose),
          sleeve: OwnPicture('gone'),
        ),
        theirs: SideLook(mat: DrawnDesign(.rays, .teal)),
        arrow: .fire,
      );
    addTearDown(looks.dispose);
    table = TableCubit(
      catalog: catalog,
      onlineRepository: server,
      playerLooks: looks,
      matchPictures: pictures,
      reconnectDelay: (_) async {},
    );
    addTearDown(table.close);
  });

  List<MatchLook> told() => [
    for (final message in server.sentMessages)
      if (message is SetMatchLookMessage) message.look,
  ];

  Future<void> greet({
    ViewerRole viewer = .p1,
    Map<PlayerSeat, MatchLook>? others = const {},
  }) async {
    if (others != null) server.emit(MatchLooksMessage(looks: others));
    server.emit(
      MatchSnapshotMessage(
        state: projectGameState(match, viewer),
        p1Handle: 'Ann',
        p2Handle: 'Ben',
      ),
    );
    await pumpEventQueue();
  }

  const mine = MatchLook(
    mat: MatchDesign(pattern: 'waves', color: 'rose'),
    arrow: 'fire',
    arrowColor: 'red',
  );

  test('the player tells it once, and again after a change', () async {
    await table.joinOnlineMatch(matchId: 'm');
    await greet();
    expect(told(), [mine]);
    await greet();
    // Nobody else sees any of this.
    looks.look = looks.look.copyWith(
      theirs: const SideLook(),
      brightness: () => .dark,
      matStrength: 1,
    );
    expect(told(), [mine]);
    looks.look = looks.look.copyWith(arrow: .brush);
    expect(told(), hasLength(2));
    expect(told().last.arrow, 'brush');
  });

  test('a Leader with a look of its own has it for the others, too', () async {
    await table.joinOnlineMatch(matchId: 'm');
    looks.look = looks.look.copyWith(
      leaders: {
        PlayerLook.leaderNumber(match.p1.leader.cardId): const LeaderLook(
          side: SideLook(mat: DrawnDesign(.stars, .amber)),
          arrow: .brush,
          arrowColor: .orange,
        ),
        PlayerLook.leaderNumber(match.p2.leader.cardId): const LeaderLook(),
      },
    );
    await greet();
    expect(told(), const [
      MatchLook(
        mat: MatchDesign(pattern: 'stars', color: 'amber'),
        arrow: 'brush',
        arrowColor: 'orange',
      ),
    ]);
    looks.look = looks.look.copyWith(leaders: const {});
    expect(told().last, mine);
  });

  test('an older server is told nothing', () async {
    await table.joinOnlineMatch(matchId: 'm');
    await greet(others: null);
    looks.look = const PlayerLook();
    await pumpEventQueue();
    expect(told(), isEmpty);
    // The other side is not that of the bot, either.
    expect((table.state as TableActive).looks, isEmpty);
  });

  test('who only watches says nothing', () async {
    await table.joinOnlineMatch(matchId: 'm');
    await greet(viewer: .spectator);
    expect(told(), isEmpty);
  });

  test('after a lost connection, the look is told again', () async {
    const other = MatchLook(arrow: 'ray');
    await table.joinOnlineMatch(matchId: 'm');
    await greet(others: const {.p2: other});
    server.emitDisconnect();
    await pumpEventQueue();
    expect((table.state as TableActive).looks, {PlayerSeat.p2: other});
    await greet(others: const {.p2: other});
    expect(told(), [mine, mine]);
    expect((table.state as TableActive).looks, {PlayerSeat.p2: other});
  });

  test('an older server after a lost connection is told nothing', () async {
    await table.joinOnlineMatch(matchId: 'm');
    await greet();
    server.emitDisconnect();
    await pumpEventQueue();
    await greet(others: null);
    looks.look = const PlayerLook();
    await pumpEventQueue();
    expect(told(), [mine]);
  });

  test('the next match begins without the look of the last opponent', () async {
    await table.joinOnlineMatch(matchId: 'm');
    await greet(others: const {.p2: MatchLook(arrow: 'ray')});
    await table.joinOnlineMatch(matchId: 'm');
    await greet(others: null);
    expect((table.state as TableActive).looks, isEmpty);
  });

  test('a match against the bot has the look that the player chose', () async {
    await table.joinOnlineMatch(matchId: 'm');
    await greet(others: const {.p2: MatchLook(arrow: 'ray')});
    await table.startSoloBot(playerDeck: buildStarterDeck(.red));
    expect((table.state as TableActive).looks, isNull);
  });

  test('a replay keeps the looks, but not a try against the bot', () async {
    const players = {PlayerSeat.p2: MatchLook(arrow: 'ray')};
    await table.loadReplay(
      record: ReplayRecord(
        matchId: 'm',
        packVersion: catalog.manifest.version,
        seed: 5,
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        actions: const [],
      ),
      viewer: .p1,
      looks: players,
    );
    expect((table.state as TableActive).looks, players);
    table.playFromHere();
    expect((table.state as TableActive).looks, isNull);
    await table.backToReplay();
    expect((table.state as TableActive).looks, players);
  });

  group('own pictures', () {
    final file = Uint8List.fromList([1, 2, 3]);
    const crop = PictureCrop(x: 0.25, zoom: 2);
    const waves = MatchLook(matPicture: MatchPicture(id: 'w'));

    TableActive shown() => table.state as TableActive;

    Future<void> choose(String id, {LookKind kind = .mat}) async {
      await looks.add(file, kind, id: id, crop: crop);
      looks.look = looks.look.withSide(
        looks.look.mine.change(kind, OwnPicture(id)),
        isMine: true,
      );
      await pumpEventQueue();
    }

    test('are told once the server has them', () async {
      final answer = Completer<GivenPicture>();
      pictures.onGive = () => answer.future;
      await choose('a');
      await table.joinOnlineMatch(matchId: 'm');
      await greet();
      expect(pictures.given, [(MatchPictureKind.mat, 'a')]);
      expect(told().single.matPicture, isNull);
      // Meanwhile, nothing is sent twice.
      await greet();
      expect(pictures.given, hasLength(1));
      answer.complete(.given);
      await pumpEventQueue();
      expect(told(), hasLength(2));
      expect(
        told().last.matPicture,
        const MatchPicture(id: 'a', x: 0.25, zoom: 2),
      );

      // Another part of it needs no other file.
      looks.crop('a', const PictureCrop());
      await pumpEventQueue();
      expect(told().last.matPicture, const MatchPicture(id: 'a'));
      expect(pictures.given, hasLength(1));
    });

    test('are sent again after a change and back', () async {
      await choose('a');
      await table.joinOnlineMatch(matchId: 'm');
      await greet();
      await choose('b');
      expect(told().last.matPicture?.id, 'b');
      await choose('a');
      expect(told().last.matPicture?.id, 'a');
      expect([for (final (_, id) in pictures.given) id], ['a', 'b', 'a']);
    });

    test('that the server refuses are not tried again and again', () async {
      pictures.onGive = () async => .refused;
      await choose('a');
      await choose('s', kind: .sleeve);
      await table.joinOnlineMatch(matchId: 'm');
      await greet();
      await greet();
      expect([for (final (_, id) in pictures.given) id], ['a', 's']);
      expect(told(), hasLength(1));
    });

    test('are tried again with the next moves if it failed', () async {
      pictures.onGive = () async => .failed;
      await choose('a');
      await table.joinOnlineMatch(matchId: 'm');
      await greet();
      expect(pictures.given, hasLength(1));
      pictures.onGive = () async => .given;
      await greet();
      expect(pictures.given, hasLength(2));
      expect(told().last.matPicture?.id, 'a');

      // Not forever.
      pictures.onGive = () async => .failed;
      await choose('b');
      for (var i = 0; i < 6; i++) {
        await greet();
      }
      expect(pictures.given, hasLength(2 + 3));
    });

    test('that another window has replaced are given once more', () async {
      await choose('a');
      await table.joinOnlineMatch(matchId: 'm');
      await greet();
      Future<void> strip() async {
        server.emit(
          MatchLooksMessage(
            looks: {.p1: told().last.withPictures((_, _) => false)},
          ),
        );
        await pumpEventQueue();
      }

      await strip();
      expect(pictures.given, hasLength(2));
      expect(told().last.matPicture?.id, 'a');
      final before = told().length;
      await strip();
      expect(pictures.given, hasLength(2));
      expect(told(), hasLength(before));
    });

    test('are sent after a lost connection only if they are gone', () async {
      await choose('a');
      await table.joinOnlineMatch(matchId: 'm');
      await greet();
      server.emitDisconnect();
      await pumpEventQueue();
      await greet(others: {.p1: told().last});
      expect(pictures.given, hasLength(1));
      expect(told().last.matPicture?.id, 'a');
      server.emitDisconnect();
      await pumpEventQueue();
      await greet();
      expect(pictures.given, hasLength(2));
      expect(told().last.matPicture?.id, 'a');
    });

    test('two windows with other pictures do not correct each other', () async {
      await choose('a');
      await table.joinOnlineMatch(matchId: 'm');
      await greet();
      final before = told().length;
      await greet(
        others: const {.p1: MatchLook(matPicture: MatchPicture(id: 'b'))},
      );
      await greet();
      expect(told(), hasLength(before));
      expect(pictures.given, hasLength(1));
    });

    test('of the opponent come once, and are gone with the match', () async {
      pictures.onFetch = (_) async => file;
      await table.joinOnlineMatch(matchId: 'm');
      await greet(others: const {.p2: waves});
      await greet(others: const {.p2: waves});
      expect(pictures.fetched, [(PlayerSeat.p2, MatchPictureKind.mat, 'w')]);
      expect(shown().lookPictures, {'p2/w': file});
      server.emitDisconnect();
      await pumpEventQueue();
      await greet(others: const {.p2: waves});
      expect(pictures.fetched, hasLength(1));
      expect(shown().lookPictures, {'p2/w': file});
      await table.joinOnlineMatch(matchId: 'm');
      await greet();
      expect(shown().lookPictures, isEmpty);
    });

    test('that come late do not get into the next match', () async {
      final answer = Completer<Uint8List?>();
      pictures.onFetch = (_) => answer.future;
      await table.joinOnlineMatch(matchId: 'm');
      await greet(others: const {.p2: waves});
      await table.joinOnlineMatch(matchId: 'm');
      await greet();
      answer.complete(file);
      await pumpEventQueue();
      expect(shown().lookPictures, isEmpty);
    });

    test('that do not come are asked for three times', () async {
      await table.joinOnlineMatch(matchId: 'm');
      for (var i = 0; i < 6; i++) {
        await greet(others: const {.p2: waves});
      }
      expect(pictures.fetched, hasLength(3));
    });

    test('of others are not even fetched if the player hides them', () async {
      pictures.onFetch = (_) async => file;
      looks.look = looks.look.copyWith(showsOthersPictures: false);
      await table.joinOnlineMatch(matchId: 'm');
      await greet(others: const {.p2: waves});
      expect(pictures.fetched, isEmpty);
      looks.look = looks.look.copyWith(showsOthersPictures: true);
      await pumpEventQueue();
      expect(shown().lookPictures, {'p2/w': file});
    });

    test('too large for others are made smaller', () async {
      final large = Uint8List(MatchPictureKind.sleeve.maxBytes + 1);
      await looks.add(large, .sleeve, id: 'l');
      expect(
        (await looks.fileForOthers('l', .sleeve))!.length,
        MatchPictureKind.sleeve.maxBytes,
      );
      expect(await looks.fileForOthers('gone', .mat), isNull);
    });
  });
}
