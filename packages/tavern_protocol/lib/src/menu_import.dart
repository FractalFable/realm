import 'package:meta/meta.dart';

import 'json_fields.dart';

/// What can be wrong with a menu in a spreadsheet.
enum MenuImportProblemKind {
  /// The text is no table: a quotation mark is never closed.
  unreadable,

  /// There is nothing below the header.
  noRows,

  /// There are more than `maxMenuCsvRows` items.
  tooManyRows,

  /// A column that every file needs is not there.
  missingColumn,

  /// Nobody knows what this column is for, or it is there twice.
  unknownColumn,

  /// A row has more cells than the header, as with a comma in a price that no
  /// quotation marks protect.
  extraCell,

  /// This cell needs something in it.
  empty,

  /// This cell has something in it that does not belong there.
  invalid,

  /// The rest of the menu has prices in another currency.
  otherCurrency,

  /// Two rows say different things about the same category.
  conflict,

  /// Two rows are about the same item.
  duplicate,

  /// More than one item on the menu has this name, so the row needs an `id`.
  ambiguous;

  /// Parses a kind from its [name].
  static MenuImportProblemKind fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'kind', 'Unknown problem.'));
}

/// Something that has to be corrected in a file before it can be imported.
@immutable
class const MenuImportProblem(
  final MenuImportProblemKind kind, {

  /// The number that the spreadsheet shows next to the row, or `null` if this
  /// is about the whole file.
  final int? row,

  /// The header of the column, or `null` if this is not about one.
  final String? column,
}) {
  /// Decodes a [MenuImportProblem] from JSON.
  factory MenuImportProblem.fromJson(Map<String, Object?> json) =>
      MenuImportProblem(
        .fromName(field(json, 'kind')),
        row: field(json, 'row'),
        column: field(json, 'column'),
      );

  /// Serializes this problem to JSON.
  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'row': ?row,
    'column': ?column,
  };

  @override
  bool operator ==(Object other) =>
      other is MenuImportProblem &&
      other.kind == kind &&
      other.row == row &&
      other.column == column;

  @override
  int get hashCode => Object.hash(kind, row, column);

  @override
  String toString() => 'MenuImportProblem(${kind.name}, $row, $column)';
}
