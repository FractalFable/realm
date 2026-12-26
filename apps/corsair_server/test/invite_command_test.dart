import 'dart:io';

import 'package:realm_server_kit/testing.dart';
import 'package:test/test.dart';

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

  test('the owner makes, lists, and cancels invite links', () async {
    final url = postgres.url(await postgres.createDatabase());
    Future<(int, String)> invite(List<String> args) async {
      final result = await Process.run(
        Platform.resolvedExecutable,
        [program, 'invite', ...args],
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
