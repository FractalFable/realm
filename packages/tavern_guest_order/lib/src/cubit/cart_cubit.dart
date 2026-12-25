import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/guest_order_repository.dart';
import '../storage/cart_draft.dart';
import '../storage/order_token_store.dart';
import '../storage/saved_text.dart';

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

  /// What one piece costs, with its options.
  Money get price =>
      options.fold(item.price, (sum, option) => sum + option.price);

  @override
  bool operator ==(Object other) =>
      other is CartItem &&
      other.item == item &&
      other.options.length == options.length &&
      other.options.indexed.every((entry) => options[entry.$1] == entry.$2);

  @override
  int get hashCode => Object.hash(item, Object.hashAll(options));
}

/// What a guest wants to order.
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

  /// This cart with what [request] asks for, if [menu] still has it like that.
  Cart withRequest(OrderItemRequest request, MenuDto menu) {
    for (final item in menu.categories.expand((category) => category.items)) {
      if (item.id == request.itemId && item.isAvailable) {
        final options = pickOptions(menu.groupsOf(item), request.optionIds);
        return options == null
            ? this
            : withQuantity(CartItem(item, options), request.quantity);
      }
    }
    return this;
  }

  /// This cart with the names and prices of [menu], without what guests can no
  /// longer have like that.
  Cart withMenu(MenuDto menu) {
    final items = {
      for (final category in menu.categories)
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

/// The cart, and how sending it went.
@immutable
sealed class CartState {
  const CartState(this.cart);

  /// What the guest wants.
  final Cart cart;

  /// Whether the guest can change the cart now.
  bool get canChange => this is CartOpen || this is CartRefused;

  @override
  bool operator ==(Object other) =>
      other is CartState &&
      other.runtimeType == runtimeType &&
      other.cart == cart;

  @override
  int get hashCode => Object.hash(runtimeType, cart);
}

/// The guest is still choosing.
final class CartOpen extends CartState {
  /// Creates an open state.
  const CartOpen(super.cart);
}

/// The order is on its way.
final class CartSending extends CartState {
  /// Creates a sending state.
  const CartSending(super.cart);
}

/// The server did not take the order, because of [error].
final class CartRefused extends CartState {
  /// Creates a refused state.
  const CartRefused(super.cart, this.error);

  /// Why the server refused.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      super == other && other is CartRefused && other.error == error;

  @override
  int get hashCode => Object.hash(super.hashCode, error);
}

/// There was no answer, so nobody knows whether the order arrived. The cart
/// stays as it is until [CartCubit.retry] has found out.
final class CartUnsure extends CartState {
  /// Creates an unsure state.
  const CartUnsure(super.cart);
}

/// Collects what a guest wants, and orders it.
class CartCubit extends Cubit<CartState> {
  /// Creates a cubit with an empty cart.
  ///
  /// What the guest chose and typed before the page loaded again comes from
  /// [saved], the items as soon as there is a menu.
  ///
  /// It calls [onPlaced] with every order that the server took, and
  /// [onMenuChanged] when the menu is no longer what the guest sees. With
  /// [needsVenueCode], a guest at a table has to give the venue's code.
  CartCubit(
    this._repository,
    this._tokens, {
    required this.onPlaced,
    required this.onMenuChanged,
    this._needsVenueCode = false,
    SavedText? saved,
  }) : _saved = saved ?? .inMemory(),
       super(CartOpen(Cart())) {
    final draft = CartDraft.decode(_saved.read());
    _waiting = draft.items;
    _note = draft.note;
    _pickupName = draft.pickupName;
    _venueCode = draft.venueCode;
  }

  final GuestOrderRepository _repository;
  final OrderTokenStore _tokens;
  final SavedText _saved;

  /// Items from before the page loaded, until there is a menu to find them on.
  List<OrderItemRequest> _waiting = const [];

  /// Called with every order that the server took.
  final void Function(OrderDto order) onPlaced;

  /// Called when the menu has to be fetched again.
  final void Function() onMenuChanged;

  /// What the guest wrote for the staff. It belongs to the cart, so it stays
  /// when a page closes, and changes only while the cart can.
  String get note => _note;
  set note(String text) {
    if (state.canChange) {
      _note = text;
      _save();
    }
  }

  /// Who collects the order, if the guest has no table. It stays for the next
  /// order, and changes only while the cart can.
  String get pickupName => _pickupName;
  set pickupName(String text) {
    if (state.canChange) {
      _pickupName = text;
      _save();
    }
  }

  /// Whether a guest at a table has to give the [venueCode]. The server can say
  /// so later than the app has learned it.
  bool get needsVenueCode => _needsVenueCode;

  /// What the guest typed as the code that they can read in the venue. It stays
  /// for the next order, and changes only while the cart can.
  String get venueCode => _venueCode;
  set venueCode(String text) {
    if (state.canChange) {
      _venueCode = text;
      _save();
    }
  }

  bool _needsVenueCode;
  String _venueCode = '';
  String _note = '';
  String _pickupName = '';
  PlaceOrderRequest? _sent;
  MenuDto? _menu;

  @override
  void onChange(Change<CartState> change) {
    super.onChange(change);
    _save(change.nextState);
  }

  /// Keeps what the guest has chosen and typed. An order that is on its way may
  /// arrive, so its items must not come back, or the guest would order twice.
  void _save([CartState? now]) {
    final state = now ?? this.state;
    _saved.write(
      CartDraft(
        items: state.canChange
            ? [..._waiting, ..._itemsOf(state.cart)]
            : const [],
        note: state.canChange ? _note : '',
        pickupName: _pickupName,
        venueCode: _venueCode,
      ).encode(),
    );
  }

  static List<OrderItemRequest> _itemsOf(Cart cart) => [
    for (final MapEntry(key: item, value: quantity) in cart.quantities.entries)
      OrderItemRequest(
        itemId: item.item.id,
        quantity: quantity,
        optionIds: {for (final option in item.options) option.id},
      ),
  ];

  /// Changes how many of [item] the guest wants, as far as one order and the
  /// latest menu allow.
  void setQuantity(CartItem item, int quantity) {
    final cart = state.cart;
    final isNew = cart.quantityOf(item.id) == 0;
    if (state.canChange &&
        quantity <= maxOrderQuantity &&
        !(isNew && cart.quantities.length >= maxOrderLines)) {
      final changed = cart.withQuantity(item, quantity);
      final menu = _menu; // Newer than what a guest looks at for a while.
      emit(CartOpen(menu == null ? changed : changed.withMenu(menu)));
    }
  }

  /// Takes over what [menu] says about the items in the cart.
  void updateMenu(MenuDto menu) {
    _menu = menu;
    final waiting = _waiting;
    _waiting = const [];
    final cart = waiting.fold(
      state.cart.withMenu(menu),
      (cart, item) => cart.withRequest(item, menu),
    );
    switch (state) {
      case CartOpen():
        emit(CartOpen(cart));
      case CartRefused(:final error):
        emit(CartRefused(cart, error)); // The guest still has to read why.
      case CartSending() || CartUnsure():
        break; // What was sent has to stay the same until it is refused.
    }
  }

  /// Orders what is in the cart to the table with this [code], or without one
  /// for [pickupName] to collect. Returns whether the server took it, and does
  /// nothing while a name or a [venueCode] is missing.
  Future<bool> send(TableCode? code) async {
    final cart = state.cart;
    final total = cart.total;
    final name = code == null ? normalizePickupName(pickupName) : null;
    final needsCode = code != null && needsVenueCode;
    final proof = needsCode ? VenueCode.tryParse(venueCode) : null;
    if (!state.canChange ||
        total == null ||
        code == null && name == null ||
        needsCode && proof == null) {
      return false;
    }
    return await _send(
      PlaceOrderRequest(
        tableCode: code,
        pickupName: name,
        venueCode: proof,
        token: .random(),
        items: _itemsOf(cart),
        note: normalizeOrderNote(note),
        expectedTotal: total,
      ),
    );
  }

  /// Sends the same order again after there was no answer. It never orders
  /// twice. Returns whether the server took it.
  Future<bool> retry() async {
    final sent = _sent;
    return state is CartUnsure &&
        sent != null &&
        await _send(sent, isRetry: true);
  }

  Future<bool> _send(PlaceOrderRequest request, {bool isRetry = false}) async {
    final cart = state.cart;
    _sent = request;
    // Before sending: if the page closes now, the guest still finds the order.
    _tokens.add(request.token);
    emit(CartSending(cart));
    final result = await _repository.place(request);
    switch (result) {
      case Ok(:final value):
        _note = '';
        if (!isClosed) {
          emit(CartOpen(Cart()));
          onPlaced(value);
        }
      case Err(:final error) when _isDefinite(error):
        // After a retry, an earlier try may still have arrived.
        if (!isRetry) {
          _tokens.remove(request.token);
        }
        if (error.fieldErrors.containsKey('venueCode')) {
          _needsVenueCode = true;
        }
        if (!isClosed) {
          final menu = _menu;
          emit(CartRefused(menu == null ? cart : cart.withMenu(menu), error));
          if (error.code == .conflict) {
            onMenuChanged();
          }
        }
      case Err():
        if (!isClosed) {
          emit(CartUnsure(cart));
        }
    }
    return result.isOk;
  }

  /// Whether the server has said no, and not only failed to say yes. Being told
  /// to slow down says nothing about an earlier try of the same order.
  static bool _isDefinite(ApiError error) => switch (error.code) {
    .networkError ||
    .serviceUnavailable ||
    .internalError ||
    .rateLimited => false,
    _ => true,
  };
}
