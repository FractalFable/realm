import 'dart:typed_data';

import 'package:meta/meta.dart';

/// A file that the person has chosen.
@immutable
class PickedFile {
  /// Creates a file.
  const PickedFile({required this.name, required this.bytes});

  /// Its name on the device.
  final String name;

  /// What is in it, or `null` if the device cannot read it or it is larger
  /// than any menu.
  final Uint8List? bytes;
}

/// Exchanges spreadsheets with the device.
abstract interface class SpreadsheetFiles {
  /// Lets the person choose a file, or returns `null` if they do not.
  ///
  /// Call this straight from their tap, before waiting for anything else, or
  /// the browser refuses.
  Future<PickedFile?> open();

  /// Gives the person a file with [text].
  void save({required String name, required String text});
}

/// Files for tests and previews.
final class FakeSpreadsheetFiles implements SpreadsheetFiles {
  /// What the person chooses next.
  PickedFile? next;

  /// The files that the person got, by name.
  final Map<String, String> saved = {};

  @override
  Future<PickedFile?> open() async => next;

  @override
  void save({required String name, required String text}) => saved[name] = text;
}
