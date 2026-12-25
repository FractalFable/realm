import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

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

/// Asks what a file would do to the menu, or does it.
@immutable
class const MenuImportRequest({
  /// The file, as `readMenuCsv` describes it.
  required final String text,

  /// Whether the file is all there is: what it does not have leaves the menu,
  /// and the order is that of the file. Otherwise it only adds and changes.
  required final bool isWholeMenu,

  /// What the person has seen and agreed to. The server imports the file only
  /// if that is still what would happen. With `null` it only looks.
  final MenuImportResult? accepted,
}) {
  /// Decodes a [MenuImportRequest] from JSON.
  factory MenuImportRequest.fromJson(Map<String, Object?> json) =>
      MenuImportRequest(
        text: field(json, 'text'),
        isWholeMenu: field(json, 'isWholeMenu'),
        accepted: switch (field<Map<String, Object?>?>(json, 'accepted')) {
          null => null,
          final result => MenuImportResult.fromJson(result),
        },
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'text': text,
    'isWholeMenu': isWholeMenu,
    'accepted': ?accepted?.toJson(),
  };
}

/// What a file does to the menu.
@immutable
class const MenuImportResult({
  /// How many items are new.
  final int added = 0,

  /// How many items are not as they were, or in another category.
  final int changed = 0,

  /// The items that leave the menu.
  final List<LocalizedText> removed = const [],

  /// How many categories that stay get another name or station.
  final int changedCategories = 0,

  /// The categories that leave the menu.
  final List<LocalizedText> removedCategories = const [],

  /// Whether the menu is any different after this, such as in its order.
  final bool hasChanges = false,

  /// What is wrong with the file. Then it does nothing.
  final List<MenuImportProblem> problems = const [],

  /// Whether this has happened, and not only would.
  final bool isDone = false,

  /// Stands for the menu that this was worked out for. Only the server knows
  /// how, so that it notices if somebody changes the menu meanwhile.
  final String basis = '',
}) {
  /// Decodes a [MenuImportResult] from JSON.
  factory MenuImportResult.fromJson(Map<String, Object?> json) =>
      MenuImportResult(
        added: field(json, 'added'),
        changed: field(json, 'changed'),
        removed: listField(json, 'removed', LocalizedText.fromJson),
        changedCategories: field(json, 'changedCategories'),
        removedCategories: listField(
          json,
          'removedCategories',
          LocalizedText.fromJson,
        ),
        hasChanges: field(json, 'hasChanges'),
        problems: listField(json, 'problems', MenuImportProblem.fromJson),
        isDone: field(json, 'isDone'),
        basis: field(json, 'basis'),
      );

  /// Returns a copy with the given fields replaced.
  MenuImportResult copyWith({bool? isDone, String? basis}) => MenuImportResult(
    added: added,
    changed: changed,
    removed: removed,
    changedCategories: changedCategories,
    removedCategories: removedCategories,
    hasChanges: hasChanges,
    problems: problems,
    isDone: isDone ?? this.isDone,
    basis: basis ?? this.basis,
  );

  /// Serializes this result to JSON.
  Map<String, Object?> toJson() => {
    'added': added,
    'changed': changed,
    'removed': [for (final name in removed) name.toJson()],
    'changedCategories': changedCategories,
    'removedCategories': [for (final name in removedCategories) name.toJson()],
    'hasChanges': hasChanges,
    'problems': [for (final problem in problems) problem.toJson()],
    'isDone': isDone,
    'basis': basis,
  };

  @override
  bool operator ==(Object other) =>
      other is MenuImportResult &&
      other.added == added &&
      other.changed == changed &&
      listEquals(other.removed, removed) &&
      other.changedCategories == changedCategories &&
      listEquals(other.removedCategories, removedCategories) &&
      other.hasChanges == hasChanges &&
      listEquals(other.problems, problems) &&
      other.isDone == isDone &&
      other.basis == basis;

  @override
  int get hashCode => Object.hash(added, changed, hasChanges, isDone, basis);

  @override
  String toString() =>
      'MenuImportResult(+$added, ~$changed, -${removed.length}, '
      '$problems, done: $isDone)';
}
