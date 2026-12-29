import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:grimoire_core/src/unzip.dart';
import 'package:grimoire_core/src/zip.dart';
import 'package:test/test.dart';

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('unzip'));
  tearDown(() => folder.deleteSync(recursive: true));

  /// Lets another program make a ZIP file of [files].
  Future<Uint8List> pack(
    Map<String, List<int>> files, {
    int level = 6,
    bool isStreamed = false,
  }) async {
    final input = File('${folder.path}/files.json')
      ..writeAsStringSync(
        jsonEncode({
          for (final MapEntry(:key, :value) in files.entries)
            key: base64Encode(value),
        }),
      );
    const script = '''
import base64, json, sys, zipfile
class Stream:
    def __init__(self, f): self.f = f
    def write(self, b): return self.f.write(b)
    def flush(self): self.f.flush()
with open(sys.argv[2], 'wb') as f:
    out = Stream(f) if sys.argv[4] == 'true' else f
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED, compresslevel=int(sys.argv[3])) as z:
        for name, data in json.load(open(sys.argv[1])).items():
            info = zipfile.ZipInfo(name, (2026, 12, 28, 9, 30, 10))
            info.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(info, base64.b64decode(data))
        z.comment = b'made by a test'
''';
    final output = File('${folder.path}/files.zip');
    final result = await Process.run('python3', [
      ...['-I', '-c', script, input.path, output.path, '$level', '$isStreamed'],
    ]);
    expect(result.stderr, isEmpty);
    return output.readAsBytesSync();
  }

  test('unpacks what another program has packed', () async {
    final random = Random(1);
    final files = {
      'Čebulice/Jeseni 🍅.md': utf8.encode('Sadi čebulice. ' * 3000),
      'short.md': utf8.encode('a'), // With the codes that DEFLATE knows.
      'empty.md': <int>[],
      'folder/': <int>[],
      // Does not get smaller, so it stays as it is, in several parts.
      'noise.bin': [for (var i = 0; i < 200000; i++) random.nextInt(256)],
      'text.bin': [
        for (var i = 0; i < 200000; i++) 97 + (random.nextInt(9) * i) % 26,
      ],
    };
    for (final (level, isStreamed) in [(0, false), (1, true), (9, false)]) {
      final found = unzip(
        await pack(files, level: level, isStreamed: isStreamed),
      );
      expect({
        for (final file in found) file.name: file.bytes(),
      }, {...files}..remove('folder/'));
      expect(found.first.modified, DateTime(2026, 12, 28, 9, 30, 10));
    }
  });

  test('unpacks an own export', () {
    final zip = zipTexts({'a.md': 'č', 'b.md': ''}, time: DateTime(2026, 5, 4));
    expect(
      {for (final file in unzip(zip)) file.name: utf8.decode(file.bytes())},
      {'a.md': 'č', 'b.md': ''},
    );
  });

  test('says so if a file is damaged, whatever the damage is', () async {
    final text = utf8.encode('Some text that repeats, some text. ' * 40);
    final zip = await pack({'a.md': text});
    expect(() => unzip(Uint8List(0)), throwsFormatException);
    expect(() => unzip(Uint8List(5000)), throwsFormatException);
    for (var end = 0; end < zip.length - 20; end += 7) {
      final part = Uint8List.sublistView(zip, 0, end);
      expect(() => unzip(part), throwsFormatException);
    }
    final fewer = Uint8List.fromList(
      zipTexts({'a': '', 'b': ''}, time: DateTime(2026)),
    );
    fewer[fewer.length - 12] = 1; // It says that there is only one file.
    expect(() => unzip(fewer), throwsFormatException);
    for (var at = 0; at < zip.length; at++) {
      final wrong = Uint8List.fromList(zip)..[at] ^= 0x55;
      try {
        for (final file in unzip(wrong)) {
          expect(file.bytes(), text, reason: 'byte $at');
        }
      } on FormatException {
        // As it should be.
      }
    }
  });
}
