import 'package:tavern_protocol/tavern_protocol.dart';

/// What to get from one supplier.
class ShoppingList({
  /// Who delivers it, or `null` for what nobody has said that about.
  required final String? supplier,
  required List<StockItemDto> items,
}) {
  /// What is running low, by name.
  final List<StockItemDto> items = List.unmodifiable(items);
}

/// Everything in [stock] that is running low, as a list for each supplier by
/// name. What has none comes last.
///
/// Names that differ only in capital letters are one supplier.
List<ShoppingList> shoppingLists(StockListDto stock) {
  final byKey = <String, List<StockItemDto>>{};
  for (final item in stock.items) {
    if (item.isLow) {
      (byKey[_keyOf(item.ordering.supplier)] ??= []).add(item);
    }
  }
  final keys = byKey.keys.toList()
    ..sort(
      (a, b) => a.isEmpty != b.isEmpty ? (a.isEmpty ? 1 : -1) : a.compareTo(b),
    );
  return [
    for (final key in keys)
      ShoppingList(
        supplier: byKey[key]!.first.ordering.supplier,
        items: byKey[key]!,
      ),
  ];
}

/// Everyone who delivers something in [stock], once each and by name.
List<String> suppliersOf(StockListDto stock) {
  final names = <String, String>{};
  for (final item in stock.items) {
    if (item.ordering.supplier case final name?) {
      names.putIfAbsent(_keyOf(name), () => name);
    }
  }
  return [for (final key in names.keys.toList()..sort()) names[key]!];
}

String _keyOf(String? supplier) => supplier?.toLowerCase() ?? '';
