import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'menu.dart';
import 'menu_options.dart';
import 'orders.dart';

/// An item with the options that a guest picked for it.
@immutable
class CartItem {
  /// Creates an entry for [item] with [options], in the order of the menu.
  CartItem(this.item, [List<MenuOptionDto> options = const []])
    : options = List.unmodifiable(options);

  /// What the menu says about the item.
  final MenuItemDto item;

  /// What the guest picked.
  final List<MenuOptionDto> options;

  /// Tells the same item with other options apart. For an item without
  /// options, it is the id of the item.
  late final String id = [
    item.id,
    for (final option in options) option.id,
  ].join('+');

  /// What one piece costs now, with its options.
  Money get price =>
      options.fold(item.currentPrice, (sum, option) => sum + option.price);

  @override
  bool operator ==(Object other) =>
      other is CartItem &&
      other.item == item &&
      other.options.length == options.length &&
      other.options.indexed.every((entry) => options[entry.$1] == entry.$2);

  @override
  int get hashCode => Object.hash(item, Object.hashAll(options));
}

/// What a guest wants to order, or a staff member for them.
@immutable
class Cart {
  /// Creates a cart with [quantities] of items, in the order they were added.
  Cart([Map<CartItem, int> quantities = const {}])
    : quantities = Map.unmodifiable(quantities);

  /// How many of each item. Never zero.
  final Map<CartItem, int> quantities;

  /// Whether there is nothing in it.
  bool get isEmpty => quantities.isEmpty;

  /// How many pieces there are in all.
  int get count => quantities.values.fold(0, (sum, quantity) => sum + quantity);

  /// How many there are of the entry with this [CartItem.id].
  int quantityOf(String id) => quantities.entries
      .where((entry) => entry.key.id == id)
      .fold(0, (sum, entry) => sum + entry.value);

  /// How many pieces of an item there are, whatever their options.
  int piecesOf(MenuItemDto item) => quantities.entries
      .where((entry) => entry.key.item.id == item.id)
      .fold(0, (sum, entry) => sum + entry.value);

  /// What it costs, or `null` if it is empty. The server has the last word.
  Money? get total => isEmpty
      ? null
      : Money(
          minorUnits: quantities.entries.fold(
            0,
            (sum, entry) => sum + entry.key.price.minorUnits * entry.value,
          ),
          currencyCode: quantities.keys.first.price.currencyCode,
        );

  /// This cart with [quantity] of [item].
  Cart withQuantity(CartItem item, int quantity) => Cart({
    for (final MapEntry(key: old, value: count) in quantities.entries)
      if (old.id != item.id) old: count else if (quantity > 0) item: quantity,
    if (quantity > 0 && quantityOf(item.id) == 0) item: quantity,
  });

  /// This cart as an app sends it.
  List<OrderItemRequest> toRequests() => [
    for (final MapEntry(key: item, value: quantity) in quantities.entries)
      OrderItemRequest(
        itemId: item.item.id,
        quantity: quantity,
        optionIds: {for (final option in item.options) option.id},
      ),
  ];

  /// This cart with what [request] asks for, if guests can still have it like
  /// that from [menu].
  Cart withRequest(OrderItemRequest request, MenuDto menu) {
    for (final item in menu.categories.expand((category) => category.items)) {
      if (item.id == request.itemId &&
          item.isAvailable &&
          menu.isServedNow(item)) {
        final options = pickOptions(menu.groupsOf(item), request.optionIds);
        return options == null
            ? this
            : withQuantity(CartItem(item, options), request.quantity);
      }
    }
    return this;
  }

  /// This cart with the names and prices of [menu], without what guests can no
  /// longer have like that. With [atAnyTime], as for staff, what is not served
  /// now stays.
  Cart withMenu(MenuDto menu, {bool atAnyTime = false}) {
    final items = {
      for (final category in menu.categories)
        if (atAnyTime || category.isServedNow)
          for (final item in category.items)
            if (item.isAvailable) item.id: item,
    };
    CartItem? renewed(CartItem old) => switch (items[old.item.id]) {
      null => null,
      final item => switch (pickOptions(menu.groupsOf(item), {
        for (final option in old.options) option.id,
      })) {
        null => null,
        final options => CartItem(item, options),
      },
    };
    return Cart({
      for (final MapEntry(key: old, value: count) in quantities.entries)
        ?renewed(old): count,
    });
  }

  @override
  bool operator ==(Object other) =>
      other is Cart &&
      other.quantities.length == quantities.length &&
      quantities.entries.every(
        (entry) => other.quantities[entry.key] == entry.value,
      );

  @override
  int get hashCode => Object.hashAllUnordered(quantities.keys);
}
