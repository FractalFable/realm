import 'dart:io';

import 'app_storage.dart';

/// Keeps each text as a file in [_folder].
///
/// A full disk, or a program that holds a file, can refuse. That is no reason
/// for an app to stop.
final class const FileAppStorage(
  final Directory _folder, {

  /// Makes the folder before each text, because somebody can have deleted it.
  /// Nothing is written if it says that this did not work.
  final bool Function(Directory folder) _prepare = _create,
}) implements AppStorage {
  static bool _create(Directory folder) {
    folder.createSync(recursive: true);
    return true;
  }

  @override
  String? read(String name) => _try(() {
    final file = _file(name);
    return file.existsSync() ? file.readAsStringSync() : null;
  });

  @override
  bool write(String name, String text) =>
      _try(() {
        if (!_prepare(_folder)) {
          return false;
        }
        // If the app or the power goes in the middle, the old text is still there.
        File('${_file(name).path}.new')
          ..writeAsStringSync(text, flush: true)
          ..renameSync(_file(name).path);
        return true;
      }) ??
      false;

  @override
  void remove(String name) => _try(() {
    final file = _file(name);
    if (file.existsSync()) {
      file.deleteSync();
    }
  });

  /// Windows does not allow all signs in the name of a file, and does not tell
  /// `a` from `A`.
  File _file(String name) {
    final safe = Uri.encodeComponent(name)
        .replaceAll('*', '%2A')
        .replaceAllMapped(RegExp('%..|[A-Z]'), (match) {
          final part = match[0]!;
          return part.length == 1 ? '^${part.toLowerCase()}' : part;
        });
    return File('${_folder.path}/$safe.txt');
  }

  static T? _try<T>(T? Function() run) {
    try {
      return run();
    } on FileSystemException {
      return null;
    }
  }
}
