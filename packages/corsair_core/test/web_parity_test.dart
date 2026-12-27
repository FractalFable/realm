import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'web/bot_matches.dart';

void main() {
  test('the bot plays the same matches in a browser as on the VM', () async {
    final folder = Directory.systemTemp.createTempSync('corsair_parity');
    addTearDown(() => folder.deleteSync(recursive: true));
    final script = '${folder.path}/bot_matches.js';
    final compiled = await Process.run(Platform.resolvedExecutable, [
      'compile',
      'js',
      '-o',
      script,
      'test/web/bot_matches.dart',
    ]);
    expect(compiled.exitCode, 0, reason: '${compiled.stdout}');
    // Compiled Dart looks for `self`, which browsers have and Node does not.
    final run = await Process.run('node', [
      '-e',
      'globalThis.self = globalThis; require(${jsonEncode(script)})',
    ]);
    expect(run.exitCode, 0, reason: '${run.stderr}');
    expect(
      const LineSplitter().convert('${run.stdout}'),
      await playBotMatches(),
    );
  }, timeout: const Timeout(Duration(minutes: 2)));
}
