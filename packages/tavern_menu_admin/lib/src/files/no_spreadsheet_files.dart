import 'spreadsheet_files.dart';

/// Only a browser has files to exchange, and this is none.
final class BrowserSpreadsheetFiles implements SpreadsheetFiles {
  /// Creates files that never are there.
  const BrowserSpreadsheetFiles();

  @override
  Future<PickedFile?> open() async => null;

  @override
  void save({required String name, required String text}) {}
}
