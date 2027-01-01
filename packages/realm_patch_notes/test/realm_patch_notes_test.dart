import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:realm_patch_notes/realm_patch_notes.dart';
import 'package:test/test.dart';

void main() {
  PatchChange change(String id, [String text = 'New: Dice.']) =>
      .parse(id, text);

  group('a version', () {
    String? version(List<String> ids) => PatchNotes.of(ids.map(change)).version;

    test('is called like its newest day', () {
      expect(
        version(['2026-12-31_b', '2027-01-02_a', '2027-01-01_c']),
        '2027.1.2',
      );
    });

    test('has a number from the second change of a day on', () {
      expect(version(['2027-01-02_a', '2027-01-02_b']), '2027.1.2.2');
      expect(
        version([
          for (var i = 0; i < 12; i++) '2027-01-02_n$i',
          '2027-01-01_a',
        ]),
        '2027.1.2.12',
      );
    });

    test('has no name without notes', () => expect(version([]), isNull));
  });

  test('the newest day comes first, and in it what is new', () {
    final notes = PatchNotes.of([
      change('2027-01-01_a', 'Fixed: A.\n\nNew: B.\n'),
      change('2027-01-01_b', 'Better: C.\r\nNew: D: e.'),
      change('2027-01-03_a', 'Fixed: F.'),
    ]);
    expect([for (final day in notes.days) day.name], ['2027.1.3', '2027.1.1']);
    expect(
      [for (final (:kind, :text) in notes.days.last.notes) (kind, text)],
      [
        (PatchNoteKind.added, 'B.'),
        (PatchNoteKind.added, 'D: e.'),
        (PatchNoteKind.better, 'C.'),
        (PatchNoteKind.fixed, 'A.'),
      ],
    );
    final again = PatchNotes.fromJson(
      jsonDecode(jsonEncode(notes.toJson())) as Map<String, Object?>,
    );
    expect(again.toJson(), notes.toJson());
  });

  test('says what is wrong with a note', () {
    for (final (id, text, problem) in [
      ('dice', 'New: Dice.', 'begin with a day'),
      ('2027-02-31_dice', 'New: Dice.', 'begin with a day'),
      ('2027-1-3_dice', 'New: Dice.', 'begin with a day'),
      ('2027-01-03_dice', ' \n', 'no note'),
      ('2027-01-03_dice', 'Dice.', 'begin with "New: "'),
      ('2027-01-03_dice', 'New: ', 'begin with "New: "'),
    ]) {
      expect(
        () => change(id, text),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            '',
            contains(problem),
          ),
        ),
      );
    }
  });

  group('the build', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('patch notes'));
    tearDown(() => folder.deleteSync(recursive: true));

    Future<ProcessResult> run() async =>
        Process.runSync(Platform.resolvedExecutable, [
          '--packages=${(await Isolate.packageConfig)!.toFilePath()}',
          File('bin/realm_patch_notes.dart').absolute.path,
          '--input=unused',
          '--output=${folder.path}/out.json',
          '--folder=notes',
        ], workingDirectory: folder.path);
    void write(String name, String text) => File('${folder.path}/notes/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);

    test('puts all notes in one file', () async {
      write('2027-01-01_a.txt', 'New: A é.');
      write('2027-01-02_b.txt', 'Fixed: B.');
      write('README.md', 'No note.');
      final result = await run();
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(jsonDecode(File('${folder.path}/out.json').readAsStringSync()), {
        '2027-01-01_a': 'New: A é.',
        '2027-01-02_b': 'Fixed: B.',
      });
      expect(
        File('${folder.path}/out.json.d').readAsStringSync(),
        allOf(contains('2027-01-01_a.txt'), contains(r'patch\ notes')),
      );
    });

    test('stops at a note that it cannot read', () async {
      write('2027-01-01_a.txt', 'A');
      final result = await run();
      expect(result.exitCode, 1);
      expect(result.stderr, contains('2027-01-01_a: a line has to begin'));
    });
  });
}
