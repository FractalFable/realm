import 'dart:convert';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:postgres/postgres.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

void main() {
  late TestPostgres postgres;
  late Directory folder;
  late String program;
  setUpAll(() async {
    postgres = await TestPostgres.start();
    folder = await Directory.systemTemp.createTemp('corsair_matches_');
    program = '${folder.path}/corsair_server.dill';
    final compiled = await Process.run(Platform.resolvedExecutable, [
      ...['compile', 'kernel', 'bin/corsair_server.dart', '-o', program],
    ]);
    expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
  });
  tearDownAll(() async {
    await postgres.stop();
    await folder.delete(recursive: true);
  });

  test('the owner gets the log of an online match, and reads it', () async {
    final name = await postgres.createDatabase();
    final server = await openCorsairServer(postgres, databaseName: name);
    final ids = [
      for (final handle in ['Ann', 'Ben'])
        (await registerTestPlayer(
          server,
          email: '$handle@example.com',
          handle: handle,
        )).$2.accountId,
    ];
    final matches = server.database.matchRepository;
    final row = (await matches.createMatch(
      mode: 'casual',
      p1AccountId: ids.first,
      p2AccountId: ids.last,
      seed: 7,
      packVersion: starterPackVersion,
      p1Deck: buildStarterDeck(.red),
      p2Deck: buildStarterDeck(.blue),
      allowSpectators: true,
      allowCoach: true,
      startedAt: DateTime.utc(2026),
    )).valueOrNull!;
    // People play both sides, so the match asks both of them.
    final terms = MatchTerms(
      choosers: PlayerSeat.values.toSet(),
      choosersPlace: true,
      placesAtOnce: true,
      choosersOrder: true,
    );
    expect(row.terms, terms);
    expect((await matches.findById(row.id))!.terms, terms);
    final catalog = buildDefaultCorsairCatalog();
    final engine = GameEngine(catalog);
    var state = engine
        .createMatch(
          matchId: row.id,
          p1Deck: row.p1Deck,
          p2Deck: row.p2Deck,
          seed: row.seed,
          terms: row.terms,
        )
        .valueOrNull!;
    for (var i = 1; i <= 12; i++) {
      final seat = engine.legalActions(state, .p1).isNotEmpty
          ? PlayerSeat.p1
          : PlayerSeat.p2;
      final action = SoloBot(catalog).chooseAction(state, seat);
      state = engine.applyAction(state, seat, action).valueOrNull!;
      await matches.appendAction(
        matchId: row.id,
        seq: state.sequence,
        actor: seat,
        action: action,
        createdAt: DateTime.utc(2026).add(Duration(seconds: i)),
      );
    }

    Future<(int, String)> run(List<String> args) async {
      final result = await Process.run(
        Platform.resolvedExecutable,
        [program, 'matches', ...args],
        environment: {
          'DATABASE_URL': postgres.url(name),
          'MIGRATIONS_DIR': 'migrations',
          'AUTH_MIGRATIONS_DIR': '../../packages/realm_auth/migrations',
        },
      );
      return (result.exitCode, '${result.stdout}${result.stderr}');
    }

    final (exported, text) = await run(['export', row.id]);
    expect(exported, 0, reason: text);
    final log = matchLogsFromJson(jsonDecode(text) as Map<String, Object?>)
        .single;
    expect((log.p1Handle, log.p2Handle), ('Ann', 'Ben'));
    expect(log.steps, hasLength(13));
    expect(log.steps.last.at, 12000);
    expect(log.steps.last.check, matchChecksum(state));
    expect(log.result, isNull);
    expect((await run(['export', 'all'])).$2, text);
    expect((await run(['export', 'nothing'])).$1, 1);

    final file = File('${folder.path}/log.json')..writeAsStringSync(text);
    final (read, report) = await run([
      ...['read', '--transcript', '--moves', file.path],
    ]);
    expect(read, 0, reason: report);
    expect(report, contains('P1 is Ann, P2 is Ben'));
    expect(report, contains('== Where the bot would have played otherwise =='));
    expect(report, contains('== Problems ==\nNone.'));
    expect(report, contains('1 matches, none of them finished.'));

    // The rules have changed: Ben had won, with an action that is refused now.
    await matches.appendAction(
      matchId: row.id,
      seq: 13,
      actor: .p1,
      action: const PlayCardAction(handInstanceId: 'nothing'),
      createdAt: DateTime.utc(2026, 1, 1, 0, 1),
    );
    await matches.finishMatch(
      matchId: row.id,
      winnerSeat: .p2,
      endReason: .zeroLifeDamage,
      endedAt: DateTime.utc(2026, 1, 1, 0, 1),
    );
    final refused = (await matches.loadLog(
      row.id,
      catalog,
      packVersion: starterPackVersion,
    ))!;
    expect(refused.steps, hasLength(13));
    expect(refused.problems.single.kind, MatchProblemKind.changed);
    expect(refused.result!.turns, 0);

    // Without that action, nobody has won when it is played again.
    final connection = await Connection.openFromUrl(postgres.url(name));
    await connection.execute('DELETE FROM match_actions WHERE seq = 13');
    await connection.close();
    final contradicted = (await matches.loadLog(
      row.id,
      catalog,
      packVersion: '2.0.0',
    ))!;
    expect(contradicted.problems.map((p) => p.text), [
      contains('version 2.0.0'),
      contains('ended with p2 as the winner, but not'),
    ]);

    file.writeAsStringSync('{"format": "corsair.match-log", "version": 1}');
    expect((await run(['read', file.path])).$2, startsWith(file.path));
    file.writeAsStringSync('[]');
    expect((await run(['read', file.path])).$1, 1);
    expect((await run(['read', '--what', file.path])).$2, contains('Usage:'));
    expect((await run(['read', '${folder.path}/none'])).$1, 1);
  });
}
