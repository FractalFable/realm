import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart';

import 'text_file.dart';

/// Whether [pickTextFile] can ask the person for a file. Where it cannot, there
/// is [findDownloads].
const bool canPickTextFile = true;

/// More than a browser keeps for an app. A larger file is a wrong one.
const _maxBytes = 50 * 1024 * 1024;

/// Asks the person for a file of the kinds in [accept], such as `.json`. Gives
/// `null` if they choose none.
Future<TextFile?> pickTextFile({String accept = ''}) {
  final input = HTMLInputElement()
    ..type = 'file'
    ..accept = accept
    ..hidden = true.toJS;
  final chosen = Completer<TextFile?>();
  void finish(FutureOr<TextFile?> file) {
    if (!chosen.isCompleted) {
      chosen.complete(file);
    }
    input.remove();
  }

  input
    ..onChange.listen(
      (_) => finish(switch (input.files?.item(0)) {
        null => null,
        final file => _read(file),
      }),
    )
    ..addEventListener('cancel', ((Event _) => finish(null)).toJS);
  // Safari on an iPhone answers only for one that is on the page.
  document.body!.append(input);
  input.click();
  return chosen.future;
}

Future<TextFile> _read(File file) async {
  String? text;
  if (file.size <= _maxBytes) {
    try {
      final bytes = (await file.arrayBuffer().toDart).toDart.asUint8List();
      text = utf8.decode(bytes);
      // No text, or the browser throws its own types, such as for a file that is
      // gone.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      text = null;
    }
  }
  return TextFile(name: file.name, text: text);
}

/// A page cannot look into the downloads.
List<TextFile> findDownloads({required String start, required String end}) =>
    const [];
