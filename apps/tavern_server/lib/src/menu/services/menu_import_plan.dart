import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// What the menu becomes with a file, or `null` if there is something wrong
/// with the file, and what to tell the person.
typedef MenuImportPlan = ({MenuDto? menu, MenuImportResult result});

/// Works out what the file in [text] makes of the [old] menu.
///
/// A row is about the item with its `id`, or else about the one with its name
/// in its category. That item keeps what the file does not say: its options,
/// whether it is sold out, and languages without a column. If the file is the
/// [isWholeMenu], other items leave the menu.
MenuImportPlan planMenuImport(
  MenuDto old,
  String text, {
  required bool isWholeMenu,
}) {
  final (:rows, :problems) = readMenuCsv(text, menuCurrency: old.currencyCode);
  final planner = _Planner(old);
  if (problems.isEmpty) {
    rows.forEach(planner.add);
  }
  final all = [...problems, ...planner.problems];
  if (all.isNotEmpty) {
    return (menu: null, result: MenuImportResult(problems: all));
  }
  final menu = isWholeMenu ? planner.onlyTheFile() : planner.withTheFile();
  return (menu: menu, result: _compare(old, menu));
}

/// Stands for everything in [menu] that an import could overwrite. What is sold
/// out is not part of that, and changes all the time.
String basisOf(MenuDto menu) {
  final text = jsonEncode([
    for (final category in menu.categories)
      category
          .copyWith(
            items: [
              for (final item in category.items)
                item.copyWith(isAvailable: true),
            ],
          )
          .toJson(),
  ]);
  // Like FNV-1a. This only has to notice changes, and nobody gains by hiding one.
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode(text)) {
    hash = (hash ^ byte) * 0x100000001b3;
  }
  return hash.toRadixString(16);
}

MenuImportResult _compare(MenuDto old, MenuDto menu) {
  Map<String, (String, MenuItemDto)> itemsOf(MenuDto menu) => {
    for (final category in menu.categories)
      for (final item in category.items) item.id: (category.id, item),
  };
  final before = itemsOf(old);
  final after = itemsOf(menu);
  final categories = {
    for (final category in menu.categories) category.id: category,
  };
  return MenuImportResult(
    added: after.keys.where((id) => !before.containsKey(id)).length,
    changed: after.entries
        .where(
          (entry) =>
              before.containsKey(entry.key) && before[entry.key] != entry.value,
        )
        .length,
    removed: [
      for (final MapEntry(key: id, value: (_, item)) in before.entries)
        if (!after.containsKey(id)) item.name,
    ],
    changedCategories: old.categories.where((category) {
      final now = categories[category.id];
      return now != null &&
          (now.name != category.name || now.station != category.station);
    }).length,
    removedCategories: [
      for (final category in old.categories)
        if (!categories.containsKey(category.id)) category.name,
    ],
    hasChanges: menu != old,
  );
}

/// A category while the rows are read.
class _Category(final String id, final MenuCategoryDto? old) {
  /// What the file says, by language.
  final names = <String, String>{};
  PrepStation? station;

  /// Its name as far as the file has been read. Writing it in small letters in
  /// a cell does not rename it.
  Map<String, String> get texts {
    final before = old?.name.translations ?? const {};
    return {
      ...before,
      for (final MapEntry(key: language, value: name) in names.entries)
        language: switch (before[language]) {
          final text? when _same(text, name) => text,
          _ => name,
        },
    };
  }

  /// What the file has in it, in its order.
  final items = <MenuItemDto>[];

  MenuCategoryDto build(List<MenuItemDto> items) => MenuCategoryDto(
    id: id,
    name: LocalizedText(texts),
    station: station ?? old?.station ?? .bar,
    items: items,
    hours: old?.hours ?? const [],
  );
}

class _Planner(final MenuDto _old) {
  final problems = <MenuImportProblem>[];

  late final _categories = [
    for (final category in _old.categories) _Category(category.id, category),
  ];

  /// In the order in which the file first names them.
  final _inFile = <_Category>{};

  /// The items that a row was about, by id.
  final _seen = <String>{};

  void add(MenuCsvRow row) {
    void complain(MenuImportProblemKind kind, String column) =>
        problems.add(.new(kind, row: row.number, column: column));

    final byId = _old.categories
        .expand((category) => category.items)
        .where((item) => item.id == row.id)
        .firstOrNull;
    final category = _categoryOf(row, byId);
    for (final MapEntry(key: language, value: text) in row.category.entries) {
      // Nobody has to fill in the same translation on every row.
      if (text.isNotEmpty && !_same(category.names[language] ??= text, text)) {
        complain(.conflict, 'category_$language');
      }
    }
    if (row.station case final station?) {
      if ((category.station ??= station) != station) {
        complain(.conflict, 'station');
      }
    }
    final nameColumn =
        'name_${row.name.entries.firstWhere((e) => e.value.isNotEmpty).key}';
    bool hasName(MenuItemDto item) =>
        _isNamed(item.name.translations, row.name);
    final sameName = byId != null
        ? const <MenuItemDto>[]
        : (category.old?.items ?? const []).where(hasName).toList();
    if (sameName.length > 1) {
      complain(.ambiguous, nameColumn);
      return;
    }
    final before = byId ?? sameName.firstOrNull;
    // Without this, the second row would silently win over the first.
    if (before == null ? category.items.any(hasName) : !_seen.add(before.id)) {
      complain(.duplicate, byId == null ? nameColumn : 'id');
      return;
    }
    _inFile.add(category);
    category.items.add(
      MenuItemDto(
        id: before?.id ?? randomCode(),
        name: _merge(before?.name, row.name)!,
        description: _merge(before?.description, row.description),
        price: row.price,
        allergens: row.allergens,
        isAvailable: before?.isAvailable ?? true,
        optionGroupIds: before?.optionGroupIds ?? const [],
      ),
    );
  }

  /// The category that [row] names. Two can have the same name, and then it is
  /// the one that [item] is in already, if any.
  _Category _categoryOf(MenuCsvRow row, MenuItemDto? item) {
    final sameName = _categories.where(
      (category) => _isNamed(category.texts, row.category),
    );
    final found =
        sameName
            .where((category) => category.old?.items.contains(item) ?? false)
            .firstOrNull ??
        sameName.firstOrNull;
    if (found != null) {
      return found;
    }
    final added = _Category(randomCode(), null);
    _categories.add(added);
    return added;
  }

  /// The menu with nothing but the file.
  MenuDto onlyTheFile() => _old.copyWith(
    categories: [
      for (final category in _inFile) category.build(category.items),
    ],
  );

  /// The menu with its own order, and what is new at the end.
  MenuDto withTheFile() => _old.copyWith(
    categories: [
      for (final category in _categories) category.build(_merged(category)),
    ],
  );

  List<MenuItemDto> _merged(_Category category) {
    final before = category.old?.items ?? const <MenuItemDto>[];
    final byId = {for (final item in category.items) item.id: item};
    return [
      for (final item in before)
        // One that a row was about, but not here, is in another category now.
        ?(byId.remove(item.id) ?? (_seen.contains(item.id) ? null : item)),
      ...byId.values,
    ];
  }
}

/// Whether [cells] name what has the name [texts]. The first column decides
/// that has a language in which both have a text.
bool _isNamed(Map<String, String> texts, Map<String, String> cells) {
  for (final MapEntry(key: language, value: cell) in cells.entries) {
    if (texts[language] case final text? when cell.isNotEmpty) {
      return _same(text, cell);
    }
  }
  return false;
}

bool _same(String a, String b) => a.toLowerCase() == b.toLowerCase();

/// [old] with what the file says. An empty cell takes the text away, and a
/// language without a column stays.
LocalizedText? _merge(LocalizedText? old, Map<String, String> cells) {
  final texts = {...?old?.translations, ...cells}
    ..removeWhere((_, text) => text.isEmpty);
  return texts.isEmpty ? null : LocalizedText(texts);
}
