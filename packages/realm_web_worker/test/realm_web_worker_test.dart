import 'dart:io';

import 'package:test/test.dart';

void main() {
  late Directory folder;

  setUp(() => folder = Directory.systemTemp.createTempSync('realm worker'));
  tearDown(() => folder.deleteSync(recursive: true));

  Future<ProcessResult> run(List<String> arguments) => Process.run(
    Platform.resolvedExecutable,
    ['run', 'realm_web_worker', '--input=unused.js', ...arguments],
  );

  test('compiles a program and lists its files', () async {
    final output = '${folder.path}/worker.js';
    final result = await run([
      '--output=$output',
      '--entry=package:realm_web_worker/src/example.dart',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(File(output).readAsStringSync(), contains('Hello from a worker'));

    final [made, files] = File('$output.d').readAsStringSync().split(': ');
    expect(made.replaceAll(r'\ ', ' ').replaceAll(r'\\', r'\'), output);
    expect(files, contains('example.dart'));
    expect(files, isNot(contains('org-dartlang-sdk')));
  });

  test('says what is wrong', () async {
    final output = '--output=${folder.path}/worker.js';
    final without = await run([output]);
    expect(without.exitCode, 1);
    expect(without.stderr, contains('--entry=<value> is missing'));

    final unknown = await run([output, '--entry=package:nobody/a.dart']);
    expect(unknown.exitCode, 1);
    expect(unknown.stderr, contains('package:nobody/a.dart is not in'));

    final broken = await run([
      output,
      '--entry=package:realm_web_worker/src/missing.dart',
    ]);
    expect(broken.exitCode, 1);
    expect(broken.stderr, contains('does not compile'));
  });
}
