import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:realm_installed_app/realm_installed_app.dart';
import 'package:realm_installed_app/src/installed_app_folder.dart';
import 'package:test/test.dart';

final _secret = 'ab' * 32;

void main() {
  late Directory root;
  late String publicKey;
  late Map<String, List<int>> server;
  late List<String> asked;
  late http.Client Function() openHttp;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('installed_app');
    publicKey = await SignedUpdateList.publicKeyOf(_secret);
    server = {};
    asked = [];
    openHttp = () => MockClient((request) async {
      expect(request.url.origin, 'https://corsair.example.com');
      final path = request.url.path.substring('/windows/'.length);
      asked.add(path);
      final bytes = server[path];
      return bytes == null
          ? http.Response('', 404)
          : http.Response.bytes(bytes, 200);
    });
    File('${root.path}/Corsair.exe').writeAsStringSync('launcher');
    File('${root.path}/server.txt')
        .writeAsStringSync('https://corsair.example.com');
  });
  tearDown(() => root.deleteSync(recursive: true));

  Directory folder(String version) =>
      Directory('${root.path}/versions/$version');

  void install(String version, Map<String, String> files) {
    for (final MapEntry(:key, :value) in files.entries) {
      File('${folder(version).path}/$key')
        ..createSync(recursive: true)
        ..writeAsStringSync(value);
    }
  }

  InstalledAppFolder open(String version, {String? key}) =>
      InstalledAppFolder.of(
        File('${folder(version).path}/corsair.exe'),
        program: 'corsair',
        updateKey: key ?? publicKey,
        openHttp: openHttp,
      )!;

  Future<void> offer(
    String version,
    Map<String, String> files, {
    String program = 'corsair',
    String platform = UpdateList.windows,
    String? secret,
  }) async {
    server.clear();
    final list = UpdateList(
      program: program,
      platform: platform,
      version: version,
      files: [
        for (final MapEntry(:key, :value) in files.entries)
          UpdateFile(
            path: key,
            size: utf8.encode(value).length,
            hash: '${sha256.convert(utf8.encode(value))}',
          ),
      ],
    );
    for (final value in files.values) {
      final bytes = utf8.encode(value);
      server['files/${sha256.convert(bytes)}.gz'] = gzip.encode(bytes);
    }
    server['update.json'] = utf8.encode(
      await SignedUpdateList.write(list, secret ?? _secret),
    );
  }

  List<String> left() => [
    for (final entity in root.listSync())
      entity.uri.pathSegments.lastWhere((name) => name.isNotEmpty),
  ];

  test('gets what is new, and takes the rest from this version', () async {
    install('1-a', {'corsair.exe': 'one', 'data/ship.txt': 'ship'});
    await offer('2-b', {'corsair.exe': 'two', 'data/ship.txt': 'ship'});
    expect(await open('1-a').update(), isTrue);
    expect(asked, [
      'update.json',
      'files/${sha256.convert(utf8.encode('two'))}.gz',
    ]);
    String read(String path) =>
        File('${folder('2-b').path}/$path').readAsStringSync();
    expect(read('corsair.exe'), 'two');
    expect(read('data/ship.txt'), 'ship');

    asked.clear();
    expect(await open('1-a').update(), isTrue, reason: 'it is there');
    expect(asked, ['update.json']);
    expect(await open('2-b').update(), isFalse);
    expect(left(), unorderedEquals(['Corsair.exe', 'server.txt', 'versions']));
  });

  test('two updates at once are one', () async {
    install('1-a', {'corsair.exe': 'one'});
    await offer('2-b', {'corsair.exe': 'two', 'data/ship.txt': 'ship'});
    final app = open('1-a');
    expect(await Future.wait([app.update(), app.update()]), [true, true]);
    expect(asked, hasLength(3));
    expect(File('${folder('2-b').path}/data/ship.txt').existsSync(), isTrue);
    expect(await app.update(), isTrue);
    expect(asked, hasLength(4), reason: 'it asked again');
  });

  test('gets a version again that is not complete any more', () async {
    install('1-a', {'corsair.exe': 'one'});
    install('2-b', {'data/ship.txt': 'shop'});
    await offer('2-b', {'corsair.exe': 'two', 'data/ship.txt': 'ship'});
    expect(await open('1-a').update(), isTrue);
    String read(String path) =>
        File('${folder('2-b').path}/$path').readAsStringSync();
    expect((read('corsair.exe'), read('data/ship.txt')), ('two', 'ship'));
  });

  test('a file that was changed here comes from the server', () async {
    install('1-a', {'corsair.exe': 'one', 'data/ship.txt': 'shop'});
    await offer('2-b', {'corsair.exe': 'one', 'data/ship.txt': 'ship'});
    expect(await open('1-a').update(), isTrue);
    expect(
      File('${folder('2-b').path}/data/ship.txt').readAsStringSync(),
      'ship',
    );
  });

  test('takes nothing that is not from the owner of the key', () async {
    install('1-a', {'corsair.exe': 'one'});
    final app = open('1-a');
    Future<void> refuses() async {
      await expectLater(app.update(), throwsFormatException);
      expect(folder('2-b').existsSync(), isFalse);
      expect(
        left(),
        unorderedEquals(['Corsair.exe', 'server.txt', 'versions']),
      );
    }

    await offer('2-b', {'corsair.exe': 'two'}, secret: 'cd' * 32);
    await refuses();

    // The list was changed after it was signed.
    await offer('2-b', {'corsair.exe': 'two'});
    server['update.json'] = utf8.encode(
      utf8.decode(server['update.json']!).replaceFirst('2-b', '3-b'),
    );
    await refuses();

    await offer('2-b', {'corsair.exe': 'two'}, platform: 'macos-arm64');
    await refuses();

    await offer('2-b', {'grimoire.exe': 'two'}, program: 'grimoire');
    await refuses();

    server['update.json'] = utf8.encode('{}');
    await refuses();
  });

  test('takes nothing that is not complete', () async {
    install('1-a', {'corsair.exe': 'one'});
    final app = open('1-a');
    await offer('2-b', {'corsair.exe': 'two', 'data/ship.txt': 'ship'});
    final ship = 'files/${sha256.convert(utf8.encode('ship'))}.gz';
    for (final bytes in [
      gzip.encode(utf8.encode('shop')),
      gzip.encode(utf8.encode('sh')),
      gzip.encode(utf8.encode('ship' * 1000)),
      utf8.encode('ship'),
      // Nothing, packed again and again.
      [for (var i = 0; i < 5000; i++) ...gzip.encode([])],
    ]) {
      server[ship] = bytes;
      await expectLater(app.update(), throwsFormatException);
      expect(folder('2-b').existsSync(), isFalse);
    }
    server.remove(ship);
    await expectLater(app.update(), throwsA(isA<HttpException>()));
    expect(folder('2-b').existsSync(), isFalse);
    expect(left(), unorderedEquals(['Corsair.exe', 'server.txt', 'versions']));
  });

  test('never goes back, and needs an address and a key', () async {
    install('20-a', {'corsair.exe': 'one'});
    await offer('3-b', {'corsair.exe': 'two'});
    expect(await open('20-a').update(), isFalse);

    await offer('21-b', {'corsair.exe': 'two'});
    expect(await open('20-a', key: '').update(), isFalse);
    for (final address in ['', 'http://corsair.example.com', 'nonsense']) {
      File('${root.path}/server.txt').writeAsStringSync(address);
      expect(open('20-a').server, isNull);
      expect(await open('20-a').update(), isFalse);
    }
    File('${root.path}/server.txt').writeAsStringSync('http://localhost:8080/');
    expect(open('20-a').server, Uri.parse('http://localhost:8080'));
  });

  test('a server without a Windows app has no update', () async {
    install('1-a', {'corsair.exe': 'one'});
    expect(await open('1-a').update(), isFalse);
  });

  test('a version that did not start is not offered again', () async {
    install('1-a', {'corsair.exe': 'one'});
    install('2-b', {'corsair.exe': 'two', 'tries.txt': '2'});
    await offer('2-b', {'corsair.exe': 'two'});
    expect(await open('1-a').update(), isFalse);
    await offer('3-c', {'corsair.exe': 'three'});
    expect(await open('1-a').update(), isTrue);
  });

  test('keeps the last version that worked', () async {
    install('8-a', {'corsair.exe': '', 'started.txt': ''});
    install('9-b', {'corsair.exe': '', 'started.txt': ''});
    install('10-c', {'corsair.exe': '', 'tries.txt': '2'});
    install('11-d', {'corsair.exe': ''});
    install('12-e', {'corsair.exe': ''});
    await open('11-d').hasStarted();
    expect(File('${folder('11-d').path}/started.txt').existsSync(), isTrue);
    expect(
      [
        for (final v in ['8-a', '9-b', '10-c', '11-d', '12-e'])
          folder(v).existsSync(),
      ],
      [false, true, false, true, true],
    );
  });

  test('is only for an app that a launcher installed', () {
    install('1-a', {'corsair.exe': 'one'});
    InstalledAppFolder? at(String path) => InstalledAppFolder.of(
      File('${root.path}/$path'),
      program: 'corsair',
      updateKey: publicKey,
    );
    expect(at('versions/1-a/corsair.exe'), isNotNull);
    expect(at('Release/corsair.exe'), isNull);
    expect(at('other/1-a/corsair.exe'), isNull);
    File('${root.path}/Corsair.exe').deleteSync();
    expect(at('versions/1-a/corsair.exe'), isNull);
  });

  test('a list has only files for a folder of its own', () {
    for (final path in [
      '../a',
      '/a',
      'a//b',
      r'a\b',
      'C:/a',
      'a/..',
      'a.',
      'a ',
      'NUL',
      'com1.txt',
      '',
    ]) {
      expect(
        () => UpdateFile.fromJson({'path': path, 'size': 1, 'hash': 'a' * 64}),
        throwsFormatException,
        reason: path,
      );
    }
    UpdateList list(String version, List<String> paths, {int size = 1}) =>
        UpdateList(
          program: 'corsair',
          platform: UpdateList.windows,
          version: version,
          files: [
            for (final path in paths)
              UpdateFile(path: path, size: size, hash: 'a' * 64),
          ],
        );
    expect(list('1-a', ['corsair.exe', 'a.txt']).files, hasLength(2));
    for (final wrong in [
      () => list('../1-a', ['corsair.exe']),
      () => list('1', ['corsair.exe']),
      () => list('1-a', ['a.txt']),
      () => list('1-a', ['corsair.exe', 'a.txt', 'A.txt']),
      () => list('1-a', ['corsair.exe'], size: UpdateList.mostBytes + 1),
    ]) {
      expect(wrong, throwsFormatException);
    }
  });
}
