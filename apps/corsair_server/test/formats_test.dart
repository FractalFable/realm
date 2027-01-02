import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:postgres/postgres.dart' hide Endpoint;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

const _red = 'starter-red';
const _blue = 'starter-blue';
const _green = 'starter-green';

/// Decks with a green Leader are out from April on, a card of the blue deck is
/// forbidden, and only in Standard. Red stays.
final _pack = CardPackManifest(
  packId: 'own',
  name: 'Own',
  version: '1',
  cards: [
    CardDefinition.fromJson({
      ...buildStarterPackManifest().cards[1].toJson(),
      'id': 'OWN-001',
    }),
  ],
  formats: [
    GameFormat(
      id: 'standard',
      name: 'Standard',
      packIds: const {'own'},
      bannedBaseIds: {buildStarterDeck(.blue).mainDeck.first.cardId},
      rotations: [
        FormatRotation(
          from: DateTime.utc(2027, 4),
          baseIds: {buildStarterDeck(.green).leaderId},
        ),
      ],
    ),
    GameFormat(id: 'extra', name: 'Extra'),
  ],
);

void main() {
  late TestPostgres postgres;
  late RunningCorsairServer server;
  late Pool<void> pool;
  late DateTime now;
  late TestBrowser ann;
  late TestBrowser ben;

  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  setUp(() async {
    now = DateTime.utc(2027, 3, 31, 23, 59);
    final name = await postgres.createDatabase();
    server = await openCorsairServer(
      postgres,
      databaseName: name,
      cardPack: _pack,
      clock: () => now,
    );
    pool = openDatabase(postgres.url(name));
    addTearDown(pool.close);
    (ann, _) = await registerTestPlayer(
      server,
      email: 'ann@example.com',
      handle: 'Ann',
    );
    (ben, _) = await registerTestPlayer(
      server,
      email: 'ben@example.com',
      handle: 'Ben',
    );
  });

  String nameOf(String id) => server.database.catalog.require(id).nameWithId;
  final oldLeader = buildStarterDeck(.green).leaderId;
  String tooOld() =>
      'Deck is not legal: ${nameOf(oldLeader)} is too old for Standard: its '
      'block has rotated out.';
  String forbidden() =>
      'Deck is not legal: '
      '${nameOf(buildStarterDeck(.blue).mainDeck.first.cardId)} is forbidden '
      'in Standard.';

  void rotate() => now = DateTime.utc(2027, 4, 1, 0, 1);

  Future<ApiResult<RoomSummaryDto>> open(String deckId, {String? formatId}) =>
      ann.call(
        createRoom,
        CreateRoomRequest(
          title: 'Table',
          visibility: .publicRoom,
          deckId: deckId,
          formatId: formatId,
        ),
      );

  Future<ApiResult<RoomSummaryDto>> enter(RoomSummaryDto room, String deckId) =>
      ben.call(joinRoom, JoinRoomRequest(code: room.code, deckId: deckId));

  test('a room is in Standard unless its host wants something else', () async {
    expect((await open(_blue)).errorOrNull?.message, forbidden());
    expect(
      (await open(_red, formatId: 'nope')).errorOrNull?.code,
      ApiErrorCode.validationFailed,
    );
    final room = (await open(_red)).valueOrNull!;
    expect(room.formatId, 'standard');

    final refused = await enter(room, _blue);
    expect(refused.errorOrNull?.message, forbidden());
    expect(refused.errorOrNull?.fieldErrors, {'deckId': 'invalidDeck'});
    final listed = await ben.call(listRooms, const EmptyPayload());
    expect(listed.valueOrNull!.rooms.single.status, RoomStatus.waiting);
    expect(listed.valueOrNull!.rooms.single.formatId, 'standard');

    final joined = (await enter(room, _green)).valueOrNull!;
    expect(joined.matchId, isNotNull);
    expect(joined.formatId, 'standard');
  });

  test('a room in Extra takes what Standard forbids', () async {
    final room = (await open(_blue, formatId: 'extra')).valueOrNull!;
    expect(room.formatId, 'extra');
    rotate();
    expect((await enter(room, _green)).valueOrNull?.matchId, isNotNull);
  });

  test('the rotation begins while the server runs', () async {
    final room = (await open(_green)).valueOrNull!;
    rotate();
    // Who came before still gets their match, but nobody new comes in with an
    // old deck.
    expect((await enter(room, _green)).errorOrNull?.message, tooOld());
    expect((await enter(room, _red)).valueOrNull?.matchId, isNotNull);
  });

  test('a start of the server closes what no longer fits', () async {
    await open(_green);
    await ben.call(
      enqueueMatchmaking,
      const EnqueueMatchmakingRequest(mode: .casual, deckId: _green),
    );
    expect(await server.database.adaptToCards(), 0);
    Future<(int, bool)> waiting() async => (
      (await ann.call(
        listRooms,
        const EmptyPayload(),
      )).valueOrNull!.rooms.length,
      (await ben.call(
        getMatchmakingStatus,
        const EmptyPayload(),
      )).valueOrNull!.inQueue,
    );
    expect(await waiting(), (1, true));
    rotate();
    await server.database.adaptToCards();
    expect(await waiting(), (0, false));
  });

  test('a room from before the formats allows every deck', () async {
    final room = (await open(_red)).valueOrNull!;
    await pool.execute('UPDATE rooms SET format_id = NULL');
    await server.database.adaptToCards();
    final joined = (await enter(room, _blue)).valueOrNull!;
    expect(joined.matchId, isNotNull);
    expect(joined.formatId, isNull);
  });

  test('matchmaking is in Standard', () async {
    Future<ApiResult<MatchmakingStatusDto>> queue(
      TestBrowser player,
      String deckId,
    ) => player.call(
      enqueueMatchmaking,
      EnqueueMatchmakingRequest(mode: .ranked, deckId: deckId),
    );
    expect((await queue(ann, _blue)).errorOrNull?.message, forbidden());
    expect((await queue(ann, _green)).valueOrNull?.inQueue, isTrue);
    rotate();
    expect((await queue(ben, _green)).errorOrNull?.message, tooOld());
    expect((await queue(ben, _red)).valueOrNull?.matchedMatchId, isNotNull);
  });

  Future<ApiResult<TournamentDto>> tournament({
    String? deckId = _red,
    String? formatId,
  }) => ann.call(
    createTournament,
    CreateTournamentRequest(
      name: 'Cup',
      deckId: deckId,
      bracketSize: 0,
      formatId: formatId,
    ),
  );

  Future<ApiResult<TournamentDto>> act(
    TestBrowser player,
    String id,
    TournamentAct act,
  ) => player.call(actInTournament, TournamentActRequest(id: id, act: act));

  test('a tournament checks decks at the sign-up and at its start', () async {
    expect((await tournament(deckId: _blue)).errorOrNull?.message, forbidden());
    final cup = (await tournament()).valueOrNull!;
    expect(cup.formatId, 'standard');
    expect(
      (await act(
        ben,
        cup.id,
        const JoinTournament(deckId: _blue),
      )).errorOrNull?.message,
      forbidden(),
    );
    await act(ben, cup.id, const JoinTournament(deckId: _green));
    rotate();
    final late = await act(ann, cup.id, const StartTournament());
    expect(late.errorOrNull?.message, contains('needed from: Ben.'));
    await act(ben, cup.id, const JoinTournament(deckId: _red));
    final started = await act(ann, cup.id, const StartTournament());
    expect(started.valueOrNull?.status, TournamentStatus.running);
    final listed = await ben.call(listTournaments, const EmptyPayload());
    expect(listed.valueOrNull!.tournaments.single.formatId, 'standard');
    expect(listed.valueOrNull!.mine?.formatId, 'standard');
  });

  test('a tournament that runs goes on over a rotation', () async {
    final cup = (await tournament()).valueOrNull!;
    await act(ben, cup.id, const JoinTournament(deckId: _green));
    await act(ann, cup.id, const StartTournament());
    rotate();
    await server.database.tournaments.tick();
    Future<TournamentDto> see() async => (await ann.call(
      getTournament,
      GetTournamentRequest(id: cup.id),
    )).valueOrNull!;
    final game = (await see()).myPairing!.game;
    for (final player in [ann, ben]) {
      await act(player, cup.id, ReadyForGame(round: 0, game: game));
    }
    final running = await see();
    expect(running.tournament!.players.any((p) => p.isOut), isFalse);
    expect(running.myPairing?.matchId, isNotNull);
  });

  test('a tournament in Extra takes what Standard forbids', () async {
    final cup = (await tournament(
      deckId: _blue,
      formatId: 'extra',
    )).valueOrNull!;
    expect(cup.formatId, 'extra');
    expect(
      (await tournament(deckId: null, formatId: 'nope')).errorOrNull?.code,
      ApiErrorCode.validationFailed,
    );
  });
}
