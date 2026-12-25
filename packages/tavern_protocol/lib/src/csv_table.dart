/// Splits [text] into rows of cells, or returns `null` if a quotation mark is
/// never closed.
///
/// Spreadsheets separate cells with a comma, a semicolon or a tab, depending on
/// the country, so this goes by the first line. Every row stays, also an empty
/// one, so that the numbers match those in the spreadsheet.
List<List<String>>? parseCsv(String text) {
  final input = text
      .replaceFirst('\ufeff', '')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');
  final separator = _separatorOf(input);
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var isQuoted = false;
  for (var i = 0; i < input.length; i++) {
    final char = input[i];
    if (isQuoted) {
      if (char != '"') {
        cell.write(char);
      } else if (i + 1 < input.length && input[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        isQuoted = false;
      }
    } else if (char == '"' && cell.isEmpty) {
      isQuoted = true;
    } else if (char == separator || char == '\n') {
      row.add(cell.toString());
      cell.clear();
      if (char == '\n') {
        rows.add(row);
        row = [];
      }
    } else {
      cell.write(char);
    }
  }
  if (isQuoted) {
    return null;
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    rows.add(row..add(cell.toString()));
  }
  return rows;
}

/// Writes [rows] so that [parseCsv] and spreadsheets can read them.
String formatCsv(List<List<String>> rows, {required String separator}) => [
  for (final row in rows)
    '${[for (final cell in row) _quoted(cell, separator)].join(separator)}\r\n',
].join();

String _quoted(String cell, String separator) =>
    cell.contains(separator) || cell.contains(_special)
    ? '"${cell.replaceAll('"', '""')}"'
    : cell;

final _special = RegExp(r'["\r\n]|^\s|\s$');

/// What stands between the cells: whatever the first line has most of.
String _separatorOf(String text) {
  final header = text.split('\n').first;
  return const [',', ';', '\t'].reduce(
    (best, other) =>
        other.allMatches(header).length > best.allMatches(header).length
        ? other
        : best,
  );
}
