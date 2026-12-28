import 'dart:convert';

import 'package:corsair_backup/corsair_backup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

import '../example_part.dart';

void main() {
  late ExamplePart one;
  late ExamplePart two;
  late FakeBackupFiles files;
  var restored = 0;

  setUp(() {
    one = ExamplePart('one', {'a', 'b'});
    two = ExamplePart('two', {});
    files = FakeBackupFiles();
    restored = 0;
  });

  Future<BackupCubit> open() async {
    final cubit = BackupCubit(
      parts: [one, two],
      files: files,
      onRestored: () => restored++,
      clock: () => DateTime(2026, 3, 4, 5, 6, 7),
    );
    addTearDown(cubit.close);
    await cubit.load();
    return cubit;
  }

  Future<void> pick(BackupCubit cubit, String? text) {
    files.picked = TextFile(name: 'x.json', text: text);
    return cubit.pick();
  }

  test('saves what is there, and brings it back', () async {
    final cubit = await open();
    expect((cubit.state as BackupReady).contents, ['2 words of one']);
    await cubit.save();
    const name = 'corsair-backup-2026-03-04-050607.json';
    expect((cubit.state as BackupReady).savedAs, name);
    expect(files.files.single.name, name);

    one.words = {'c'};
    files.picked = files.files.single;
    await cubit.pick();
    final chosen = cubit.state as BackupChosen;
    expect(chosen.contents, ['2 words of one']);
    expect(chosen.file.savedAt.toLocal(), DateTime(2026, 3, 4, 5, 6, 7));
    expect(one.words, {'c'});
    expect(restored, 0);

    await cubit.restore();
    expect((cubit.state as BackupRestored).news, ['Words of one are back.']);
    expect(one.words, {'a', 'b', 'c'});
    expect(restored, 1);
    await cubit.back();
    expect((cubit.state as BackupReady).contents, ['3 words of one']);
  });

  test('saves nothing if a part cannot be read or the disk is full', () async {
    final cubit = await open();
    two.problem = 'No answer.';
    await cubit.save();
    expect(files.files, isEmpty);
    expect(
      (cubit.state as BackupReady).saveProblem,
      'Nothing was saved. No answer.',
    );
    two.problem = null;
    files.canSave = false;
    await cubit.save();
    final ready = cubit.state as BackupReady;
    expect(ready.savedAs, isNull);
    expect(ready.saveProblem, 'The file could not be saved here.');
  });

  test('refuses other files, and goes on', () async {
    final cubit = await open();
    for (final text in [
      null,
      '',
      '[1]',
      '{"format":"corsair.match-log","version":1}',
      '{"format":"corsair.backup","version":1}',
      '{"format":"corsair.backup","version":1,"savedAt":"x","parts":{}}',
    ]) {
      await pick(cubit, text);
      expect(
        (cubit.state as BackupReady).openProblem,
        startsWith('This file is not a backup'),
        reason: text,
      );
    }
    await pick(cubit, '{"format":"corsair.backup","version":2}');
    expect(
      (cubit.state as BackupReady).openProblem,
      contains('newer version of the app'),
    );
    files.picked = null;
    await cubit.pick();
    expect(cubit.state, isA<BackupReady>());
  });

  test('restores the rest of a damaged backup', () async {
    final cubit = await open();
    await pick(
      cubit,
      jsonEncode({
        'format': 'corsair.backup',
        'version': 1,
        'savedAt': '2026-01-01T00:00:00Z',
        'parts': {
          'one': {'not': 'a list'},
          'two': ['z'],
          'three': 3,
          'four': null,
        },
      }),
    );
    expect((cubit.state as BackupChosen).contents, [
      'Words of one: damaged',
      '1 words of two',
      'Something that this version of the app does not know',
    ]);
    await cubit.restore();
    expect((cubit.state as BackupRestored).news, [
      'Words of one: this part of the backup is damaged.',
      'Words of two are back.',
    ]);
    expect(one.words, {'a', 'b'});
    expect(two.words, {'z'});
  });

  test('finishes a restore after the dialog has closed', () async {
    final cubit = await open();
    await pick(
      cubit,
      BackupFile(
        savedAt: DateTime(2026),
        parts: const {
          'two': ['z'],
        },
      ).encode(),
    );
    final restoring = cubit.restore();
    await cubit.close();
    await restoring;
    expect(two.words, {'z'});
    expect(restored, 1);
  });

  test('forgets a file that comes after the dialog has closed', () async {
    final cubit = await open();
    files.picked = const TextFile(name: 'x', text: '{}');
    final picking = cubit.pick();
    await cubit.close();
    await picking;
    expect(cubit.state, isA<BackupReady>());
  });

  test('offers the files in the downloads where none can be chosen', () async {
    files = FakeBackupFiles(canPick: false);
    final cubit = await open();
    await cubit.save();
    final found = (cubit.state as BackupReady).found;
    expect(found, hasLength(1));
    await cubit.open(found.single);
    expect(cubit.state, isA<BackupChosen>());
  });
}
