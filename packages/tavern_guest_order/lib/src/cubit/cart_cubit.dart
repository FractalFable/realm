import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/guest_order_repository.dart';
import '../storage/cart_draft.dart';
import '../storage/order_token_store.dart';
import '../storage/saved_text.dart';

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

  /// Whether the server refused the cart because of a newer menu.
  bool _needsMenu = false;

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
            ? [..._waiting, ...state.cart.toRequests()]
            : const [],
        note: state.canChange ? _note : '',
        pickupName: _pickupName,
        venueCode: _venueCode,
      ).encode(),
    );
  }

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

  /// Takes over a [menu] that came while the guest looked at the last one. If
  /// that would change the cart, the cart stays until the server refuses it, so
  /// that nothing goes from it without a word.
  void followMenu(MenuDto menu) {
    if (_needsMenu || state.cart.withMenu(menu) == state.cart) {
      updateMenu(menu);
    } else {
      _menu = null; // The last one says nothing about what the guest adds now.
    }
  }

  /// Takes over what [menu] says about the items in the cart.
  void updateMenu(MenuDto menu) {
    _menu = menu;
    _needsMenu = false;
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
        items: cart.toRequests(),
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
        _needsMenu = false;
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
            _needsMenu = true;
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
