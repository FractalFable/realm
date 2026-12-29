import 'package:corsair_core/corsair_core.dart';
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
  late TableCubit table;

  setUp(() {
    server = FakeMatchSessionRepository();
    addTearDown(server.dispose);
    looks = PlayerLooks(MemoryAppStorage())
      ..look = const PlayerLook(
        mine: SideLook(
          mat: DrawnDesign(.waves, .rose),
          sleeve: OwnPicture('a'),
        ),
        theirs: SideLook(mat: DrawnDesign(.rays, .teal)),
        arrow: .fire,
      );
    addTearDown(looks.dispose);
    table = TableCubit(
      catalog: catalog,
      onlineRepository: server,
      playerLooks: looks,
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
}
