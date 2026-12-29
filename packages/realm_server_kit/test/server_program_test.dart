import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart' show PgException;
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:test/test.dart';

Future<Process> _start(Map<String, String> environment) => Process.start(
  Platform.resolvedExecutable,
  ['run', 'test/fixtures/example_server.dart'],
  environment: environment,
);

void main() {
  test('serves until it is told to stop', () async {
    final server = await _start({'PORT': '0'});
    addTearDown(() => server.kill(ProcessSignal.sigkill));
    final lines = StreamIterator(
      server.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    expect(await lines.moveNext(), isTrue);
    final port = RegExp(r'^example_server listening on 127\.0\.0\.1:(\d+)$')
        .firstMatch(lines.current)?[1];
    expect(port, isNotNull, reason: lines.current);
    expect(await lines.moveNext(), isTrue);
    expect(lines.current, 'A hint.');

    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final request = await client.get('127.0.0.1', int.parse(port!), '/health');
    expect((await request.close()).statusCode, 200);

    server.kill();
    expect(await lines.moveNext(), isTrue);
    expect(lines.current, 'Stopped.');
    expect(await server.exitCode, 0);
  }, testOn: '!windows');

  test('explains a wrong setting without a stack trace', () async {
    final server = await _start({'PORT': 'eighty'});
    final errors = await utf8.decodeStream(server.stderr);
    expect(
      errors.trim(),
      'PORT must be a number from 0 to 65535, not "eighty".',
    );
    expect(await server.exitCode, 1);
  });

  test('fails with code 1 for what the operator can fix', () async {
    addTearDown(() => exitCode = 0);
    for (final error in [
      const FormatException('Usage'),
      StateError('A wrong setting'),
      PgException('no such database'),
      TimeoutException('slow'),
      const SocketException('refused'),
    ]) {
      exitCode = 0;
      await runServerProgram(() => Future.error(error));
      expect(exitCode, 1, reason: '$error');
    }
    exitCode = 0;
    // A mistake in the program itself keeps its stack trace.
    await expectLater(
      runServerProgram(() => throw ArgumentError('bug')),
      throwsArgumentError,
    );
  });
}
