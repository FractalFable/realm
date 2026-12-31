import 'dart:convert';
import 'dart:io';

import 'package:realm_client/src/file_app_storage.dart';
import 'package:realm_client/src/find_in_folder.dart';
import 'package:realm_client/src/save_in_folder.dart';
import 'package:test/test.dart';

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('app_storage'));
  tearDown(() => folder.deleteSync(recursive: true));

  group('FileAppStorage', () {
    FileAppStorage open() => FileAppStorage(Directory('${folder.path}/a/b'));

    test('keeps texts for the next start', () {
      expect(open().read('note'), isNull);
      expect(open().write('note', 'one'), isTrue);
      expect(open().write('note', 'two – ②'), isTrue);
      expect(open().read('note'), 'two – ②');
      open().remove('note');
      expect(open().read('note'), isNull);
      open().remove('note');
    });

    test('writes nothing into a folder that is not as it should be', () {
      final place = Directory('${folder.path}/a')..createSync();
      final storage = FileAppStorage(place, prepare: (_) => false);
      expect(storage.write('note', 'one'), isFalse);
      expect(place.listSync(), isEmpty);
    });

    test('takes any name, and tells large letters from small ones', () {
      const names = ['a', 'A', 'a.b', 'a/b', r'a\b', '../a', 'a:b*?"<>|', '^a'];
      for (final name in names) {
        expect(open().write(name, 'text of $name'), isTrue);
      }
      for (final name in names) {
        expect(open().read(name), 'text of $name');
      }
      final files = [
        for (final file in Directory('${folder.path}/a/b').listSync())
          file.uri.pathSegments.last.toLowerCase(),
      ];
      expect(files.toSet(), hasLength(names.length));
    });

    test('says when it could not keep something', () {
      File('${folder.path}/a').writeAsStringSync('no folder');
      expect(open().write('note', 'one'), isFalse);
      expect(open().read('note'), isNull);
      open().remove('note');
    });
  });

  group('saveInFolder', () {
    test('never replaces a file', () {
      for (final text in ['one', 'two', 'three']) {
        expect(
          saveInFolder(folder, name: 'log.json', bytes: utf8.encode(text)),
          isTrue,
        );
      }
      String read(String name) =>
          File('${folder.path}/$name').readAsStringSync();
      expect(read('log.json'), 'one');
      expect(read('log (1).json'), 'two');
      expect(read('log (2).json'), 'three');
    });

    test('says when there is no such folder', () {
      expect(
        saveInFolder(Directory('${folder.path}/x'), name: 'a', bytes: const []),
        isFalse,
      );
    });
  });

  group('findInFolder', () {
    test('finds the newest files of one kind', () {
      for (final name in ['b-1.json', 'b-3.json', 'b-2.json', 'b-4.txt', 'c']) {
        File('${folder.path}/$name').writeAsStringSync('of $name – ②');
      }
      Directory('${folder.path}/b-9.json').createSync();
      final found = findInFolder(folder, start: 'b-', end: '.json', max: 2);
      expect([for (final file in found) file.name], ['b-3.json', 'b-2.json']);
      expect(found.first.text, 'of b-3.json – ②');
    });

    test('says when a file is no text, and when there is no folder', () {
      File('${folder.path}/b.json').writeAsBytesSync([0xFF, 0xFE, 0x00]);
      expect(findInFolder(folder, start: 'b', end: '').single.text, isNull);
      final none = Directory('${folder.path}/x');
      expect(findInFolder(none, start: '', end: ''), isEmpty);
    });
  });
}
