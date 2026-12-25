import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart';

import 'spreadsheet_files.dart';

/// Uses the browser's window for files, and its downloads.
final class BrowserSpreadsheetFiles implements SpreadsheetFiles {
  /// Creates the files.
  const BrowserSpreadsheetFiles();

  /// The server takes 1 MB, and packing the text for it makes it larger.
  static const _maxBytes = 800 * 1024;

  @override
  Future<PickedFile?> open() {
    final input = HTMLInputElement()
      ..type = 'file'
      ..accept = '.csv,.txt,text/csv'
      ..hidden = true.toJS;
    final chosen = Completer<PickedFile?>();
    void finish(FutureOr<PickedFile?> file) {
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

  static Future<PickedFile> _read(File file) async {
    Uint8List? bytes;
    if (file.size <= _maxBytes) {
      try {
        bytes = (await file.arrayBuffer().toDart).toDart.asUint8List();
        // The browser throws its own types, such as for a file that is gone.
        // ignore: avoid_catches_without_on_clauses
      } catch (_) {
        bytes = null;
      }
    }
    return PickedFile(name: file.name, bytes: bytes);
  }

  @override
  void save({required String name, required String text}) {
    final url = URL.createObjectURL(
      Blob([text.toJS].toJS, BlobPropertyBag(type: 'text/csv;charset=utf-8')),
    );
    final link = HTMLAnchorElement()
      ..href = url
      ..download = name;
    document.body!.append(link);
    link
      ..click()
      ..remove();
    // The download may not have started yet.
    Timer(const Duration(minutes: 1), () => URL.revokeObjectURL(url));
  }
}
