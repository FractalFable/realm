import 'dart:io';
import 'dart:isolate';

/// Compiles the Dart program `--entry` to JavaScript in the file `--output`.
///
/// Flutter runs this for an asset that names this package as its transformer,
/// and ignores what the asset itself (`--input`) says.
Future<void> main(List<String> arguments) async {
  String valueOf(String name) => arguments
      .firstWhere(
        (argument) => argument.startsWith('--$name='),
        orElse: () => _stop('--$name=<value> is missing.'),
      )
      .substring(name.length + 3);

  final output = valueOf('output');
  final entry = Uri.parse(valueOf('entry'));
  final program = await Isolate.resolvePackageUri(entry);
  final packages = await Isolate.packageConfig;
  if (program == null || packages == null) {
    _stop('$entry is not in a package that this app depends on.');
  }

  final mode = Platform.environment['FLUTTER_BUILD_MODE'];
  final compiled = await Process.run(Platform.resolvedExecutable, [
    'compile',
    'js',
    // Like Flutter does for the app itself, but never slow, because work that
    // needs a worker takes long.
    if (mode == 'release') '-O4' else '-O2',
    '--no-source-maps',
    '--packages=${packages.toFilePath()}',
    '--output=$output',
    program.toFilePath(),
  ]);
  if (compiled.exitCode != 0) {
    _stop('$entry does not compile.\n${compiled.stdout}${compiled.stderr}');
  }

  // Tells Flutter which files the program is made of, in the format of make.
  final uris = File('$output.deps');
  final files = [
    for (final line in uris.readAsLinesSync())
      if (Uri.tryParse(line) case final uri? when uri.isScheme('file'))
        uri.toFilePath(),
  ];
  uris.deleteSync();
  String escape(String path) =>
      path.replaceAll(r'\', r'\\').replaceAll(' ', r'\ ');
  File('$output.d')
      .writeAsStringSync('${escape(output)}: ${files.map(escape).join(' ')}');
}

Never _stop(String problem) {
  stderr.writeln('realm_web_worker: $problem');
  exit(1);
}
