@TestOn('mac-os')
library;

import 'dart:io';

import 'package:realm_client/realm_client.dart';
import 'package:realm_client/src/device_folders.dart';
import 'package:realm_client/src/private_folder.dart';
import 'package:test/test.dart';

void main() {
  test('keeps texts for the next start', () {
    openAppStorage('test').write('note', 'one');
    addTearDown(() => openAppStorage('test').remove('note'));
    expect(openAppStorage('test').read('note'), 'one');
  });

  test('nobody else can open the folder, also if it was deleted', () {
    final storage = openAppStorage('test-private');
    final folder = appFolder('test-private')!;
    addTearDown(() => folder.deleteSync(recursive: true));
    for (var i = 0; i < 2; i++) {
      if (folder.existsSync()) folder.deleteSync(recursive: true);
      expect(storage.write('note', 'one'), isTrue);
      expect(folder.statSync().modeString(), 'rwx------');
    }
  });

  test('nobody else can open a private folder', () {
    final parent = Directory.systemTemp.createTempSync();
    addTearDown(() => parent.deleteSync(recursive: true));
    final folder = Directory('${parent.path}/a/b é')
      ..createSync(recursive: true);
    Process.runSync('chmod', ['755', folder.path]);
    expect(makePrivate(folder), isTrue);
    expect(folder.statSync().modeString(), 'rwx------');

    final file = File('${parent.path}/file')..createSync();
    expect(makePrivate(Directory('${file.path}/x')), isFalse);
  });
}
