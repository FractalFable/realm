import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:realm_installed_app/realm_installed_app.dart';

const _usage = '''
Makes what a server gives to installed apps.

  release public-key
      Prints the key that the app needs (openInstalledApp).
  release pack <folder of the app> <launcher> <zip of the app> <program>
               <version> <new folder>
      Writes update.json, files/, and the file that people get.

The secret key, 64 random hexadecimal digits, is in REALM_UPDATE_KEY.''';

Future<void> main(List<String> args) async {
  final key = Platform.environment['REALM_UPDATE_KEY']?.trim() ?? '';
  try {
    switch (args) {
      case ['public-key']:
        stdout.writeln(await SignedUpdateList.publicKeyOf(key));
      case [
        'pack',
        final folder,
        final launcher,
        final zip,
        final program,
        final version,
        final out,
      ]:
        await _pack(
          Directory(folder),
          launcher: File(launcher),
          zip: File(zip),
          program: program,
          version: version,
          out: Directory(out),
          key: key,
        );
      default:
        throw const FormatException(_usage);
    }
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    exitCode = 64;
  }
}

Future<void> _pack(
  Directory folder, {
  required File launcher,
  required File zip,
  required String program,
  required String version,
  required Directory out,
  required String key,
}) async {
  Directory('${out.path}/files').createSync(recursive: true);
  final start = folder.absolute.path.length + 1;
  final files = <UpdateFile>[];
  for (final file in folder.absolute.listSync(recursive: true)) {
    if (file is! File) continue;
    final bytes = file.readAsBytesSync();
    final hash = '${sha256.convert(bytes)}';
    files.add(
      UpdateFile(
        path: file.path.substring(start).replaceAll(r'\', '/'),
        size: bytes.length,
        hash: hash,
      ),
    );
    File('${out.path}/files/$hash.gz')
        .writeAsBytesSync(GZipCodec(level: 9).encode(bytes));
  }
  files.sort((a, b) => a.path.compareTo(b.path));
  // As the app will read it, so that nobody gets what it would refuse.
  final list = UpdateList.fromJson(
    jsonDecode(
      jsonEncode(
        UpdateList(
          program: program,
          platform: UpdateList.windows,
          version: version,
          files: files,
        ).toJson(),
      ),
    ),
  );
  File('${out.path}/update.json')
      .writeAsStringSync(await SignedUpdateList.write(list, key));

  // See launcher.cpp. The server adds its address at the end.
  final app = zip.readAsBytesSync();
  final name = '${program[0].toUpperCase()}${program.substring(1)}.exe';
  File('${out.path}/$name').writeAsBytesSync([
    ...launcher.readAsBytesSync(),
    ...app,
    ...ascii.encode('\nREALM-APP:${app.length}:$version:\n'),
  ]);
  stdout.writeln('$name: ${files.length} files, version $version');
}
