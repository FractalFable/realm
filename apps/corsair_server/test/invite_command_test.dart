import 'dart:io';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

import 'test_harness.dart';

void main() {
  late TestPostgres postgres;
  late Directory folder;
  late String program;
  setUpAll(() async {
    postgres = await TestPostgres.start();
    folder = await Directory.systemTemp.createTemp('corsair_invite_');
    // Compiled once, because `dart run` would do it again for every command.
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

  Future<(int, String)> run(String url, List<String> args) async {
    final result = await Process.run(
      Platform.resolvedExecutable,
      [program, ...args],
      environment: {
        'DATABASE_URL': url,
        'MIGRATIONS_DIR': 'migrations',
        'AUTH_MIGRATIONS_DIR': '../../packages/realm_auth/migrations',
        'PUBLIC_URL': 'https://example.com',
        'CORSAIR_REGISTRATION_MODE': 'inviteOnly',
      },
    );
    return (result.exitCode, '${result.stdout}${result.stderr}');
  }

  test('the owner makes a link for a forgotten password', () async {
    final name = await postgres.createDatabase();
    final server = await openCorsairServer(postgres, databaseName: name);
    await registerTestPlayer(
      server,
      email: 'mara@example.com',
      handle: 'Mara of Port',
    );
    // Without quotes, the name arrives in pieces.
    final (made, text) = await run(postgres.url(name), [
      ...['reset-password', 'mara', 'of', 'port'],
    ]);
    expect(made, 0, reason: text);
    expect(text, contains('Mara of Port (mara@example.com)'));
    final token = RegExp(
      r'^https://example\.com/#/reset/([A-Za-z0-9_-]{43})$',
      multiLine: true,
    ).firstMatch(text)![1]!;
    final session = await server.openBrowser().call(
      acceptInvite,
      AcceptInviteRequest(token: token, password: 'quiet-anchor-meadow-7'),
    );
    expect(session.valueOrNull?.email, 'mara@example.com');

    final (missing, problem) = await run(postgres.url(name), [
      ...['reset-password', 'nobody@example.com'],
    ]);
    expect(missing, 1);
    expect(problem, contains('no player'));
    expect((await run(postgres.url(name), ['reset-password'])).$1, 1);
  });

  test('the owner lists, removes, and restores players', () async {
    final name = await postgres.createDatabase();
    final url = postgres.url(name);
    final server = await openCorsairServer(postgres, databaseName: name);
    Future<(int, String)> players(List<String> args) =>
        run(url, ['players', ...args]);
    expect((await players(['list'])).$2, contains('Nobody'));

    final (mara, account) = await registerTestPlayer(
      server,
      email: 'mara@example.com',
      handle: 'Mara of Port',
    );
    final (finn, _) = await registerTestPlayer(
      server,
      email: 'finn@example.com',
      handle: 'Finn',
    );
    final deck = await saveStarterDeck(mara);
    final room = await mara.call(
      createRoom,
      CreateRoomRequest(
        title: 'Open',
        visibility: .publicRoom,
        deckId: deck.id,
      ),
    );
    expect(room.isOk, isTrue, reason: '${room.errorOrNull}');
    Future<int> openRooms() async => (await finn.call(
      listRooms,
      const EmptyPayload(),
    )).valueOrNull!.rooms.length;
    expect(await openRooms(), 1);
    Future<MatchmakingStatusDto> queue(TestBrowser browser) async {
      final own = await saveStarterDeck(browser);
      return (await browser.call(
        enqueueMatchmaking,
        EnqueueMatchmakingRequest(mode: .casual, deckId: own.id),
      )).valueOrNull!;
    }

    expect((await queue(mara)).inQueue, isTrue);

    final (listed, list) = await players(['list']);
    expect(listed, 0, reason: list);
    expect(list, contains('Mara of Port (mara@example.com), since '));
    expect(list, isNot(anyOf(contains('REMOVED'), contains('invite link'))));

    // Without quotes, the name arrives in pieces.
    final (removed, text) = await players(['remove', 'mara', 'of', 'port']);
    expect(removed, 0, reason: text);
    expect(text, contains('Mara of Port (mara@example.com)'));
    Future<ApiErrorCode?> decks(TestBrowser browser) async =>
        (await browser.call(listDecks, const EmptyPayload())).errorOrNull?.code;
    expect(await decks(mara), ApiErrorCode.unauthorized);
    expect(await decks(finn), isNull);
    expect(await openRooms(), 0);
    expect((await queue(finn)).inQueue, isTrue, reason: 'Mara is gone');
    Future<bool> canSignIn() async => (await server.openBrowser().call(
      signIn,
      const SignInRequest(email: 'mara@example.com', password: testPassword),
    )).isOk;
    expect(await canSignIn(), isFalse);

    // An unused link would let them make another account.
    await run(url, ['invite']);
    final (_, after) = await players(['list']);
    expect(after, matches(RegExp(r'mara@example\.com\).*REMOVED')));
    expect(after, isNot(matches(RegExp(r'finn@example\.com\).*REMOVED'))));
    expect(after, contains('unused invite link'));

    final (restored, back) = await players(['restore', 'mara@example.com']);
    expect(restored, 0, reason: back);
    expect(back, contains('with the same password'));
    expect(await canSignIn(), isTrue);
    final ticket = await server.database.matchmaking.status(account.accountId);
    expect(ticket.inQueue, isFalse, reason: 'It went with the removal');

    await run(url, ['reset-password', 'mara@example.com']);
    await players(['remove', 'mara@example.com']);
    final (_, without) = await players(['restore', 'mara@example.com']);
    expect(without, contains('reset-password'));

    final (missing, problem) = await players(['remove', 'nobody']);
    expect(missing, 1);
    expect(problem, contains('no player'));
    for (final args in [
      <String>[],
      ['remove'],
      ['restore'],
    ]) {
      final (code, usage) = await players(args);
      expect(code, 1, reason: '$args');
      expect(usage, contains('Usage:'), reason: '$args');
    }
  });

  test('the owner makes, lists, and cancels invite links', () async {
    final url = postgres.url(await postgres.createDatabase());
    Future<(int, String)> invite(List<String> args) =>
        run(url, ['invite', ...args]);

    final (made, links) = await invite(['3']);
    expect(made, 0, reason: links);
    final [first, second, third] = RegExp(
      r'^([0-9a-f]{8})  (https://example\.com/#/invite/[A-Za-z0-9_-]{43})$',
      multiLine: true,
    ).allMatches(links).toList();

    final (listed, list) = await invite(['list']);
    expect(listed, 0, reason: list);
    for (final link in [first, second, third]) {
      expect(
        list,
        matches(
          RegExp(
            '^${link[1]}(  \\d{4}-\\d\\d-\\d\\d \\d\\d:\\d\\d UTC){2}\$',
            multiLine: true,
          ),
        ),
      );
    }

    final (cancelled, _) = await invite(['cancel', first[1]!, second[2]!]);
    expect(cancelled, 0);
    final (again, problem) = await invite(['cancel', first[1]!]);
    expect(again, 1);
    expect(problem, contains('Nothing to cancel'));
    final (_, left) = await invite(['list']);
    expect(left, isNot(anyOf(contains(first[1]), contains(second[1]))));
    expect(left, contains(third[1]));

    final (missing, usage) = await invite(['cancel']);
    expect(missing, 1);
    expect(usage, contains('Usage:'));
    expect((await invite(['cancel', 'all'])).$2, contains('cancelled: 1'));
    expect((await invite(['list'])).$2, contains('No invite link'));
  });
}
