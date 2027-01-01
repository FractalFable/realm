import 'dart:convert';
import 'dart:io';

import 'package:realm_patch_notes/realm_patch_notes.dart';

/// Writes the patch notes in `--folder` to `--output`, as JSON.
///
/// Flutter runs this for an asset that names this package as its transformer,
/// and ignores what the asset itself (`--input`) says. The folder is from that
/// of the app. A note that cannot be read stops the build, and so the tests.
void main(List<String> arguments) {
  String? valueOf(String name) => arguments
      .where((argument) => argument.startsWith('--$name='))
      .firstOrNull
      ?.substring(name.length + 3);

  final (output, folder) = (valueOf('output'), valueOf('folder'));
  if (output == null || folder == null) {
    _stop('--output and --folder are needed.');
  }
  final files = [
    for (final file in Directory(folder).listSync())
      if (file is File && file.path.endsWith('.txt')) file,
  ]..sort((a, b) => a.path.compareTo(b.path));
  try {
    final notes = PatchNotes.of([
      for (final file in files)
        .parse(
          file.uri.pathSegments.last.replaceFirst('.txt', ''),
          file.readAsStringSync(),
        ),
    ]);
    File(output).writeAsStringSync(jsonEncode(notes.toJson()));
  } on FormatException catch (error) {
    _stop(error.message);
  }

  // Tells Flutter when to look again, in the format of make. It cannot watch for
  // new files, but looks after each commit if the app has realm_build_version.
  String escape(String path) =>
      path.replaceAll(r'\', r'\\').replaceAll(' ', r'\ ');
  final wanted = [for (final file in files) file.absolute.path];
  File('$output.d')
      .writeAsStringSync('${escape(output)}: ${wanted.map(escape).join(' ')}');
}

Never _stop(String message) {
  stderr.writeln('realm_patch_notes: $message');
  exit(1);
}
