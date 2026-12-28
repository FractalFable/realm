import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late RunningCorsairServer server;
  late TestBrowser red;
  late TestBrowser blue;
  late TestBrowser watcher;
  late String redId;
  late String matchId;
  late GameState state;

  setUp(() async {
    server = await openCorsairServer(postgres);
    Future<(TestBrowser, String)> join(String name) async {
      final (browser, profile) = await registerTestPlayer(
        server,
        email: '$name@example.com',
        handle: name,
      );
      return (browser, profile.accountId);
    }

    final String blueId;
    (red, redId) = await join('RedCaptain');
    (blue, blueId) = await join('BlueCaptain');
    (watcher, _) = await join('Watcher');
    final match = (await server.database.matches.createMatch(
      mode: 'casual',
      p1AccountId: redId,
      p2AccountId: blueId,
      p1Deck: buildStarterDeck(.red),
      p2Deck: buildStarterDeck(.blue),
    )).valueOrNull!;
    matchId = match.meta.id;
    state = match.state;
  });

  /// Plays [count] moves of whoever has to move.
  Future<void> play(int count) async {
    final match = (await server.database.matches.loadMatch(matchId))!;
    final engine = GameEngine(server.database.catalog);
    for (var i = 0; i < count; i++) {
      state = match.state;
      final seat = PlayerSeat.values.firstWhere(
        (seat) => engine
            .legalActions(state, seat)
            .any((action) => action is! ConcedeAction),
      );
      await server.database.matches.submitAction(
        matchId: matchId,
        accountId: seat == .p1
            ? match.meta.p1AccountId
            : match.meta.p2AccountId,
        expectedSequence: state.sequence,
        action: SoloBot(server.database.catalog).chooseAction(state, seat),
      );
    }
    state = match.state;
  }

  Future<void> giveUp() => server.database.matches.submitAction(
    matchId: matchId,
    accountId: redId,
    expectedSequence: state.sequence,
    action: const ConcedeAction(),
  );

  Future<ApiErrorCode?> mark(TestBrowser player, int sequence) async =>
      (await player.call(
        setCheckpoint,
        SetCheckpointRequest(matchId: matchId, sequence: sequence),
      )).errorOrNull?.code;

  Future<List<int>> checkpointsOf(TestBrowser player) async =>
      (await player.call(
        getReplay,
        GetReplayRequest(matchId: matchId),
      )).valueOrNull!.record.checkpoints;

  test('each player finds their own checkpoints in the replay', () async {
    await play(6);
    expect(await mark(red, 5), isNull);
    expect(await mark(red, 0), isNull);
    // An answer can get lost, so it is sent again.
    expect(await mark(red, 5), isNull);
    expect(await mark(blue, 3), isNull);
    await giveUp();

    expect(await checkpointsOf(red), [0, 5]);
    expect(await checkpointsOf(blue), [3]);
    // Whoever may watch the replay does not get them.
    expect(await checkpointsOf(watcher), isEmpty);
  });

  test('only moments of an own match count', () async {
    await play(2);
    expect(await mark(red, 3), ApiErrorCode.validationFailed);
    expect(await mark(red, -1), ApiErrorCode.validationFailed);
    expect(await mark(watcher, 1), ApiErrorCode.notFound);
    expect(await mark(server.openBrowser(), 1), ApiErrorCode.unauthorized);
    for (final other in ['x', '00000000-0000-4000-8000-000000000000']) {
      final answer = await red.call(
        setCheckpoint,
        SetCheckpointRequest(matchId: other, sequence: 0),
      );
      expect(answer.errorOrNull?.code, ApiErrorCode.notFound);
    }
    await giveUp();
    expect(await checkpointsOf(red), isEmpty);
  });

  test('the end by the clock can be marked, too', () async {
    await play(4);
    final over = await server.database.matches.forfeitOutOfTime(
      matchId,
      .p2,
      sequence: state.sequence,
    );
    final shown = over!.state.sequence;
    expect(shown, 5);
    expect(await mark(red, shown), isNull);
    expect(await mark(red, shown), isNull);
    expect(await mark(red, shown + 1), ApiErrorCode.validationFailed);
    expect(await checkpointsOf(red), [4]);
  });

  test('a match has room for 20 of each player, also all at once', () async {
    const max = SetCheckpointRequest.maxPerMatch;
    await play(max + 4);
    final answers = await Future.wait([
      for (var i = 0; i < max + 4; i++) mark(red, i),
    ]);
    expect(answers.where((code) => code == null), hasLength(max));
    expect(answers.nonNulls.toSet(), {ApiErrorCode.conflict});
    expect(await mark(blue, 1), isNull);
    await giveUp();
    final kept = await checkpointsOf(red);
    expect(kept, hasLength(max));
    // One that is there already can still be sent again.
    expect(await mark(red, kept.first), isNull);
  });
}
