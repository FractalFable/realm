import 'dart:convert';
import 'dart:io';

/// Writes the commit that an app is built from to `--output`, such as
/// `1a2b3c4d5e6f_2026-12-27`, with `+changed` after it if files of the app were
/// changed since then. The file is empty where there is no Git.
///
/// Flutter runs this for an asset that names this package as its transformer,
/// and ignores what the asset itself (`--input`) says. Each `--path` is a file or
/// folder that the app is made of, from the top of the repository.
void main(List<String> arguments) {
  List<String> valuesOf(String name) => [
    for (final argument in arguments)
      if (argument.startsWith('--$name=')) argument.substring(name.length + 3),
  ];

  final output = valuesOf('output').firstOrNull;
  final paths = [for (final path in valuesOf('path')) ':/$path'];
  if (output == null || paths.isEmpty) {
    stderr.writeln('realm_build_version: --output and --path are needed.');
    exit(1);
  }

  final commit = _git(['log', '-1', '--abbrev=12', '--format=%h_%cs']);
  final changes = _git([
    'status',
    '--porcelain',
    '--untracked-files=no',
    '--',
    ...paths,
  ]);
  final tracked = _git(['ls-files', '-z', '--full-name', '--', ...paths]);
  // Without its files, this is the repository of something else around the app.
  if (commit == null || changes == null || (tracked ?? '').isEmpty) {
    stderr.writeln('realm_build_version: Git does not know this app.');
    File(output).writeAsStringSync('');
    return;
  }
  File(output).writeAsStringSync('$commit${changes.isEmpty ? '' : '+changed'}');

  // Tells Flutter when to look again, in the format of make: after a commit, a
  // pull, or a change to a file of the app.
  final top = _git(['rev-parse', '--show-toplevel'])!;
  String inGit(String name) =>
      File(_git(['rev-parse', '--git-path', name])!).absolute.path;
  final names = tracked!.split('\u0000').where((name) => name.isNotEmpty);
  final (there, gone) = (<String>[], <String>[]);
  for (final name in names) {
    final path = '$top/$name';
    (File(path).existsSync() ? there : gone).add(path);
  }
  final history = inGit('logs/HEAD');
  final files = [
    if (File(history).existsSync()) history,
    // Flutter can't wait for a file that is gone. Git writes this one when it
    // brings such a file back.
    if (gone.isNotEmpty) inGit('index'),
    ...there,
  ];
  String escape(String path) =>
      path.replaceAll(r'\', r'\\').replaceAll(' ', r'\ ');
  File('$output.d')
      .writeAsStringSync('${escape(output)}: ${files.map(escape).join(' ')}');
}

/// What Git answers, or `null` if it is missing or refuses.
String? _git(List<String> arguments) {
  try {
    final result = Process.runSync(
      'git',
      arguments,
      // Not the code page of Windows, which would take names apart.
      stdoutEncoding: utf8,
    );
    return result.exitCode == 0 ? '${result.stdout}'.trim() : null;
  } on ProcessException {
    return null;
  }
}
