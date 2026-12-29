import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart';

import 'picked_file.dart';

/// Whether [pickFiles] can ask the person for files.
bool get canPickFiles => true;

/// Whether it can also ask for a whole folder. Older phones cannot.
final bool canPickFolder = HTMLInputElement().has('webkitdirectory');

/// Asks the person for files of the kinds in [accept], such as `.md`, or for a
/// folder with everything in it. Gives no files if they choose none.
///
/// Only files that [reads] wants are read, and together no more than [maxBytes].
Future<List<PickedFile>> pickFiles({
  required bool Function(String path) reads,
  required int maxBytes,
  String accept = '',
  bool isFolder = false,
}) {
  final input = HTMLInputElement()
    ..type = 'file'
    ..multiple = true
    ..hidden = true.toJS;
  if (isFolder) {
    input.webkitdirectory = true;
  } else {
    input.accept = accept;
  }
  final chosen = Completer<List<PickedFile>>();
  void finish(FutureOr<List<PickedFile>> files) {
    if (!chosen.isCompleted) {
      chosen.complete(files);
    }
    input.remove();
  }

  input
    ..onChange.listen((_) {
      final list = input.files;
      finish(
        _readAll(
          [for (var i = 0; i < (list?.length ?? 0); i++) list!.item(i)!],
          reads,
          maxBytes,
        ),
      );
    })
    ..addEventListener('cancel', ((Event _) => finish(const [])).toJS);
  // Safari on an iPhone answers only for one that is on the page.
  document.body!.append(input);
  input.click();
  return chosen.future;
}

Future<List<PickedFile>> _readAll(
  List<File> files,
  bool Function(String path) reads,
  int maxBytes,
) async {
  final picked = <PickedFile>[];
  var room = maxBytes;
  for (final file in files) {
    final folders = file.webkitRelativePath;
    final path = folders.isEmpty ? file.name : folders;
    Uint8List? bytes;
    final isTooLarge = reads(path) && file.size > room;
    if (reads(path) && !isTooLarge) {
      room -= file.size;
      try {
        bytes = (await file.arrayBuffer().toDart).toDart.asUint8List();
        // The browser throws its own types, such as for a file that is gone.
        // ignore: avoid_catches_without_on_clauses
      } catch (_) {
        bytes = null;
      }
    }
    picked.add(
      PickedFile(
        path: path,
        bytes: bytes,
        modified: DateTime.fromMillisecondsSinceEpoch(file.lastModified),
        isTooLarge: isTooLarge,
      ),
    );
  }
  return picked;
}
