import 'dart:io';
import 'dart:isolate';

import 'package:test/test.dart';

void main() {
  late Directory folder;
  late String program;
  late String packages;

  setUpAll(() async {
    program = File('bin/realm_build_version.dart').absolute.path;
    packages = (await Isolate.packageConfig)!.toFilePath();
  });
  setUp(() => folder = Directory.systemTemp.createTempSync('realm build'));
  tearDown(() => folder.deleteSync(recursive: true));

  void git(List<String> arguments) {
    final result = Process.runSync('git', [
      '-c',
      'user.name=Example',
      '-c',
      'user.email=dev@example.com',
      '-c',
      'commit.gpgsign=false',
      ...arguments,
    ], workingDirectory: folder.path);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  }

  File write(String name, String text) => File('${folder.path}/$name')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  /// Runs it from the folder of the app, as Flutter does.
  String run() {
    final output = '${folder.path}/out.txt';
    final result = Process.runSync(
      Platform.resolvedExecutable,
      [
        '--packages=$packages',
        program,
        '--input=unused',
        '--output=$output',
        '--path=app',
        '--path=packages',
      ],
      workingDirectory: '${folder.path}/app',
      // A folder above the temporary one is none of its business.
      environment: {'GIT_CEILING_DIRECTORIES': folder.parent.path},
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return File(output).readAsStringSync();
  }

  test('says the commit, and whether the app was changed since then', () {
    write('app/a.dart', 'a');
    write('packages/b c.dart', 'b');
    write('notes.md', 'n');
    git(['init', '--quiet']);
    git(['add', '.']);
    git(['commit', '--quiet', '-m', 'First']);

    final first = run();
    expect(first, matches(RegExp(r'^[0-9a-f]{12}_\d{4}-\d\d-\d\d$')));
    write('notes.md', 'not in the app');
    expect(run(), first);
    write('packages/b c.dart', 'changed');
    expect(run(), '$first+changed');

    git(['commit', '--quiet', '-am', 'Second']);
    final second = run();
    expect(second, isNot(startsWith(first)));
    expect(second, isNot(contains('+')));
  });

  test('lists the files after which Flutter has to ask again', () {
    write('app/a.dart', 'a');
    write('packages/b c.dart', 'b');
    write('packages/gone.dart', 'g');
    write('notes.md', 'n');
    git(['init', '--quiet']);
    git(['add', '.']);
    git(['commit', '--quiet', '-m', 'First']);
    run();
    String listed() =>
        File('${folder.path}/out.txt.d')
            .readAsStringSync()
            .replaceAll(r'\\', '/');
    expect(listed(), contains('gone.dart'));
    expect(listed(), isNot(contains('.git/index')));

    File('${folder.path}/packages/gone.dart').deleteSync();
    expect(run(), endsWith('+changed'));

    final files = listed();
    expect(files, contains('app/a.dart'));
    expect(files, contains(r'packages/b\ c.dart'));
    expect(files, contains('.git/logs/HEAD'));
    expect(files, isNot(contains('notes.md')));
    // A file that is not there would stop the build, and Git writes its index
    // when it brings the file back.
    expect(files, isNot(contains('gone.dart')));
    expect(files, contains('.git/index'));
    final index = File('${folder.path}/.git/index');
    final before = index.readAsBytesSync();
    git(['checkout', '--quiet', '--', 'packages/gone.dart']);
    expect(index.readAsBytesSync(), isNot(before));
  });

  test('finds the files of a folder with letters of any language', () {
    folder = Directory('${folder.path}/Jörg')..createSync();
    write('app/š.dart', 'a');
    git(['init', '--quiet']);
    git(['add', '.']);
    git(['commit', '--quiet', '-m', 'First']);
    run();
    expect(
      File('${folder.path}/out.txt.d').readAsStringSync(),
      allOf(contains('Jörg/app/š.dart'), isNot(contains('.git/index'))),
    );
    folder = folder.parent;
  });

  test('does not take the commit of a repository around the app', () {
    write('app/a.dart', 'a');
    write('notes.md', 'n');
    git(['init', '--quiet']);
    git(['add', 'notes.md']);
    git(['commit', '--quiet', '-m', 'Something else']);
    expect(run(), isEmpty);
  });

  test('says nothing where there is no Git', () {
    write('app/a.dart', 'a');
    expect(run(), isEmpty);
  });
}
