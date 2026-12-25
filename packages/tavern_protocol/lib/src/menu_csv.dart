import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'csv_table.dart';
import 'menu.dart';
import 'menu_import.dart';

/// The most items that a file can have.
const maxMenuCsvRows = 1000;

/// More problems than this help nobody.
const _maxProblems = 50;

/// One item in a spreadsheet.
///
/// The texts are by language, in the order of the columns. A text that is empty
/// has a column, but nothing in its cell.
@immutable
class const MenuCsvRow({
  /// The number that the spreadsheet shows next to it.
  required final int number,

  /// Which item on the menu it is, if the file says so.
  required final String? id,
  required final Map<String, String> category,
  required final PrepStation? station,
  required final Map<String, String> name,
  required final Map<String, String> description,
  required final Money price,
  required final Set<Allergen> allergens,
});

/// Reads a menu from a spreadsheet that was saved as CSV.
///
/// Each row is an item. The first row names the columns, in any order:
///
/// - `category_en`, `name_en`: at least one language of each. The first one that
///   the menu has too says which category or item it is.
/// - `price`, such as `3.80` or `3,80`.
/// - `allergens`: the names of [Allergen] or their labels, separated by commas,
///   or `none`. An empty cell is an error, so that nobody forgets them.
/// - Optional: `id`, `description_en`, `station` (`bar` or `kitchen`), and
///   `currency`, for a menu that has no prices yet.
///
/// Prices are in [menuCurrency], or without one in that of the file.
({List<MenuCsvRow> rows, List<MenuImportProblem> problems}) readMenuCsv(
  String text, {
  required String? menuCurrency,
}) {
  final reader = _Reader(menuCurrency);
  final rows = reader.read(text);
  final problems = reader.problems.take(_maxProblems).toList();
  return (rows: problems.isEmpty ? rows : const [], problems: problems);
}

class _Reader(var String? _currency) {
  final problems = <MenuImportProblem>[];

  List<MenuCsvRow> read(String text) {
    final table = parseCsv(text);
    if (table == null) {
      problems.add(const .new(.unreadable));
      return const [];
    }
    final columns = _readHeader(table.firstOrNull ?? const []);
    final items = [
      for (final (index, cells) in table.indexed.skip(1))
        if (cells.any((cell) => cell.trim().isNotEmpty)) (index + 1, cells),
    ];
    if (problems.isEmpty && items.isEmpty) {
      problems.add(const .new(.noRows));
    } else if (items.length > maxMenuCsvRows) {
      problems.add(const .new(.tooManyRows));
    }
    if (problems.isNotEmpty) {
      return const [];
    }
    return [
      for (final (number, cells) in items) ?_readRow(number, columns, cells),
    ];
  }

  /// The name of each column. It is empty if there is no header.
  List<String> _readHeader(List<String> cells) {
    final columns = [
      for (final cell in cells)
        cell.trim().toLowerCase().replaceFirstMapped(
          _region,
          (match) => match[0]!.toUpperCase(),
        ),
    ];
    final seen = <String>{};
    for (final (index, column) in columns.indexed) {
      if (column.isNotEmpty &&
          (!_known.hasMatch(column) || !seen.add(column))) {
        problems.add(.new(.unknownColumn, row: 1, column: cells[index].trim()));
      }
    }
    for (final (needed, prefix) in const [
      ('category_en', 'category_'),
      ('name_en', 'name_'),
      ('price', 'price'),
      ('allergens', 'allergens'),
    ]) {
      if (!seen.any((column) => column.startsWith(prefix))) {
        problems.add(.new(.missingColumn, column: needed));
      }
    }
    return columns;
  }

  MenuCsvRow? _readRow(int number, List<String> columns, List<String> cells) {
    final before = problems.length;
    void complain(MenuImportProblemKind kind, [String? column]) =>
        problems.add(.new(kind, row: number, column: column));

    if (cells.length > columns.length) {
      complain(.extraCell); // Also an empty one: something moved it there.
      return null;
    }
    final values = <String, String>{};
    for (final (index, cell) in cells.indexed) {
      final column = columns[index];
      if (column.isNotEmpty) {
        values[column] = cell.trim();
      } else if (cell.trim().isNotEmpty) {
        complain(.extraCell);
        return null; // The cells are in the wrong columns.
      }
    }
    Map<String, String> texts(String prefix) => {
      for (final column in columns)
        if (column.startsWith(prefix))
          column.substring(prefix.length): values[column] ?? '',
    };
    void check(String prefix, bool Function(LocalizedText text) isValid) {
      for (final MapEntry(key: language, value: text) in texts(
        prefix,
      ).entries) {
        if (text.isNotEmpty && !isValid(LocalizedText({language: text}))) {
          complain(.invalid, '$prefix$language');
        }
      }
    }

    for (final prefix in const ['category_', 'name_']) {
      if (texts(prefix) case final all
          when all.values.every((text) => text.isEmpty)) {
        complain(.empty, '$prefix${all.keys.first}');
      }
      check(prefix, isMenuName);
    }
    check('description_', isMenuDescription);

    final station = values['station']?.toLowerCase() ?? '';
    if (station.isNotEmpty && !PrepStation.values.any(_named(station))) {
      complain(.invalid, 'station');
    }
    final price = _readPrice(values, complain);
    final allergens = _readAllergens(values['allergens'] ?? '');
    if (allergens == null) {
      complain(
        (values['allergens'] ?? '').isEmpty ? .empty : .invalid,
        'allergens',
      );
    }
    if (problems.length > before || price == null || allergens == null) {
      return null;
    }
    return MenuCsvRow(
      number: number,
      id: switch (values['id'] ?? '') {
        '' => null,
        final id => id,
      },
      category: texts('category_'),
      station: station.isEmpty ? null : .fromName(station),
      name: texts('name_'),
      description: texts('description_'),
      price: price,
      allergens: allergens,
    );
  }

  Money? _readPrice(
    Map<String, String> values,
    void Function(MenuImportProblemKind kind, [String? column]) complain,
  ) {
    final typed = (values['currency'] ?? '').toUpperCase();
    final currency = typed.isEmpty ? _currency : typed;
    if (currency == null) {
      complain(.empty, 'currency');
      return null;
    }
    if (currency != _currency) {
      if (_currency != null) {
        complain(.otherCurrency, 'currency');
        return null;
      }
      if (!Money.isCurrency(currency)) {
        complain(.invalid, 'currency');
        return null;
      }
      _currency = currency; // The other rows have to agree.
    }
    var text = values['price'] ?? '';
    if (text.isEmpty) {
      complain(.empty, 'price');
      return null;
    }
    // Spreadsheets add this to cells that they show as money.
    for (final sign in [currency, ?_signs[currency]]) {
      if (text.startsWith(sign)) {
        text = text.substring(sign.length);
      } else if (text.endsWith(sign)) {
        text = text.substring(0, text.length - sign.length);
      }
    }
    final price = Money.tryParse(text, currencyCode: currency);
    if (price == null || !isMenuPrice(price.minorUnits)) {
      complain(.invalid, 'price');
      return null;
    }
    return price;
  }

  static Set<Allergen>? _readAllergens(String text) {
    if (text.toLowerCase() == _noAllergens) {
      return const {};
    }
    final found = <Allergen>{};
    for (final part in text.split(_betweenAllergens)) {
      final allergen = _allergens[part.trim().toLowerCase()];
      if (allergen == null) {
        return null;
      }
      found.add(allergen);
    }
    return found;
  }

  static bool Function(Enum value) _named(String name) =>
      (value) => value.name == name;

  static final _known = RegExp(
    '^(id|station|price|currency|allergens|'
    r'(category|name|description)_[a-z]{2,3}(-[A-Z]{2})?)$',
  );
  static final _region = RegExp(r'-[a-z]{2}$');
  static final _betweenAllergens = RegExp('[,;|/\n]');
  static const _signs = {'EUR': '€', 'GBP': '£', 'USD': r'$'};
  static final Map<String, Allergen> _allergens = {
    for (final allergen in Allergen.values) ...{
      allergen.name: allergen,
      for (final label in allergen.label.translations.values)
        label.toLowerCase(): allergen,
    },
  };
}

const _noAllergens = 'none';

/// Writes [menu] as a file that [readMenuCsv] and spreadsheets can read.
///
/// It has columns for every language on the menu, and for [languages]. In
/// countries with a decimal comma, spreadsheets expect semicolons between the
/// cells, and could take `3.80` for a date: that is what [hasDecimalComma] is
/// for. More than [maxMenuCsvRows] items have to be split up before anyone can
/// read them. What guests can choose about an item, and whether it is sold out, is
/// not in the file.
String writeMenuCsv(
  MenuDto menu, {
  required bool hasDecimalComma,
  Set<String> languages = const {},
}) {
  final items = menu.categories.expand((category) => category.items);
  final all = {
    ...languages,
    for (final category in menu.categories) ...category.name.translations.keys,
    for (final item in items) ...{
      ...item.name.translations.keys,
      ...?item.description?.translations.keys,
    },
  };
  List<String> texts(LocalizedText? text) => [
    for (final language in all) text?.translations[language] ?? '',
  ];
  final table = [
    [
      'id',
      for (final language in all) 'category_$language',
      'station',
      for (final language in all) 'name_$language',
      for (final language in all) 'description_$language',
      'price',
      'currency',
      'allergens',
    ],
    for (final category in menu.categories)
      for (final item in category.items)
        [
          item.id,
          ...texts(category.name),
          category.station.name,
          ...texts(item.name),
          ...texts(item.description),
          if (hasDecimalComma)
            item.price.decimalText.replaceAll('.', ',')
          else
            item.price.decimalText,
          item.price.currencyCode,
          if (item.allergens.isEmpty)
            _noAllergens
          else
            [
              for (final allergen in Allergen.values)
                if (item.allergens.contains(allergen)) allergen.name,
            ].join(', '),
        ],
  ];
  // Without the mark in front, Excel takes č for something else.
  return '\ufeff${formatCsv(table, separator: hasDecimalComma ? ';' : ',')}';
}
