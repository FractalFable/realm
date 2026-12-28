import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_push_device/tavern_push_device.dart';

import '../repositories/guest_order_repository.dart';
import '../storage/order_token_store.dart';

/// Whether the guest hears on this device that a takeaway order is ready.
@immutable
sealed class OrderNotices {
  const OrderNotices();
}

/// There is nothing to offer: no order to wait for, a server that sends none, or
/// nobody knows yet.
final class OrderNoticesHidden extends OrderNotices {
  /// Creates the state.
  const OrderNoticesHidden();
}

/// This device cannot show notifications.
final class OrderNoticesUnsupported extends OrderNotices {
  /// Creates the state for a device with this [support].
  const OrderNoticesUnsupported(this.support);

  /// Why not. Never [PushSupport.ready].
  final PushSupport support;

  @override
  bool operator ==(Object other) =>
      other is OrderNoticesUnsupported && other.support == support;

  @override
  int get hashCode => support.hashCode;
}

/// The guest can turn them on.
final class OrderNoticesOff extends OrderNotices {
  /// Creates the state.
  const OrderNoticesOff({this.wasRefused = false});

  /// Whether the guest or the browser has just said no.
  final bool wasRefused;

  @override
  bool operator ==(Object other) =>
      other is OrderNoticesOff && other.wasRefused == wasRefused;

  @override
  int get hashCode => wasRefused.hashCode;
}

/// They are being turned on or off.
final class OrderNoticesChanging extends OrderNotices {
  /// Creates the state.
  const OrderNoticesChanging({required this.isTurningOn});

  /// Whether they will be on.
  final bool isTurningOn;

  @override
  bool operator ==(Object other) =>
      other is OrderNoticesChanging && other.isTurningOn == isTurningOn;

  @override
  int get hashCode => isTurningOn.hashCode;
}

/// The guest wants them, but the server does not know of every order yet.
final class OrderNoticesUnsure extends OrderNotices {
  /// Creates the state.
  const OrderNoticesUnsure();
}

/// The guest hears about every order, also with the page closed.
final class OrderNoticesOn extends OrderNotices {
  /// Creates the state.
  const OrderNoticesOn();
}

/// Tells the server which browser to notify about the guest's takeaway orders.
///
/// The browser remembers that the guest wants this, and the server only until an
/// order is over. So [follow] the orders: this tells the server about new ones,
/// and tries again after an error each time that somebody asks for them.
class OrderNoticesCubit extends Cubit<OrderNotices> {
  /// Creates a cubit that waits for [follow]. It writes notifications in the
  /// [language] of the moment.
  OrderNoticesCubit(
    this._repository,
    this._tokens,
    this._device, {
    required this.language,
    required this.onTold,
  }) : super(const OrderNoticesHidden());

  final GuestOrderRepository _repository;
  final OrderTokenStore _tokens;
  final PushDevice _device;

  /// The language of the app now.
  final GuestLanguage Function() language;

  /// Called once the server knows of new orders. One can have become ready just
  /// before, which no notification says, so ask for them again.
  final void Function() onTold;

  PushKeyDto? _key;
  PushSubscriptionDto? _browser;

  /// The orders to wait for.
  Set<String> _waiting = const {};

  /// What the server knows.
  Set<String> _told = const {};
  GuestLanguage? _toldIn;

  bool _isUpdating = false;

  /// Goes up with each tap of the guest, so that late answers can be dropped.
  int _turn = 0;

  /// Call it with all [orders] each time that somebody has asked for them.
  Future<void> follow(List<OrderDto> orders) async {
    if (isClosed) {
      return;
    }
    _waiting = {
      for (final OrderDto(:id, :status, :table) in orders)
        if (table.isTakeaway && (status == .placed || status == .accepted)) id,
    };
    if (_waiting.isEmpty) {
      if (state is! OrderNoticesChanging) {
        emit(const OrderNoticesHidden());
      }
      return;
    }
    await _update();
  }

  /// Turns them on. Call it straight from the guest's tap, because the browser
  /// then asks them.
  Future<void> turnOn() async {
    final key = _key?.publicKey;
    if (isClosed || state is! OrderNoticesOff || key == null) {
      return;
    }
    final turn = ++_turn;
    final asking = _device.subscribe(key);
    emit(const OrderNoticesChanging(isTurningOn: true));
    final browser = await asking;
    if (_isStale(turn)) {
      return;
    }
    _browser = browser;
    if (browser == null) {
      _show(_off(wasRefused: true));
      return;
    }
    await _update();
  }

  /// Turns them off, for later orders too.
  Future<void> turnOff() async {
    if (isClosed ||
        (state is! OrderNoticesOn && state is! OrderNoticesUnsure)) {
      return;
    }
    final turn = ++_turn;
    _browser = null;
    _told = const {};
    emit(const OrderNoticesChanging(isTurningOn: false));
    // From here on nothing arrives. If the server does not hear of it, the push
    // service will tell it.
    await _device.unsubscribe();
    await _repository.stopNotices(_tokens.load());
    if (!_isStale(turn)) {
      _show(_off());
    }
  }

  /// Finds out whether they are on, and then tells the server what it does not
  /// know yet. One at a time.
  Future<void> _update() async {
    if (state is OrderNoticesOn && !_told.containsAll(_waiting)) {
      // Not true for the new order yet.
      _show(const OrderNoticesChanging(isTurningOn: true));
    }
    if (_isUpdating) {
      return; // It looks again before it ends.
    }
    _isUpdating = true;
    try {
      final key = _key ?? await _loadKey();
      if (isClosed || key?.publicKey == null) {
        return;
      }
      var isNew = false;
      while (_browser != null && !_isTold) {
        if (!await _tell(_browser!)) {
          return;
        }
        isNew = true;
      }
      if (isClosed || state is OrderNoticesChanging && _browser == null) {
        return; // The guest is turning them off.
      }
      _show(
        _browser != null
            ? const OrderNoticesOn()
            : switch (state) {
                // What went wrong stays, or the guest could not read it.
                OrderNoticesOff() => state,
                _ => _off(),
              },
      );
      if (isNew) {
        onTold();
      }
    } finally {
      _isUpdating = false;
    }
  }

  bool get _isTold => _toldIn == language() && _told.containsAll(_waiting);

  /// Fetches the key, and finds what the browser remembers. Returns `null` after
  /// an error, and the next [follow] tries again.
  Future<PushKeyDto?> _loadKey() async {
    final key = (await _repository.fetchNoticeKey()).valueOrNull;
    if (key?.publicKey case final publicKey? when !isClosed) {
      _browser = await _device.resume(publicKey);
    }
    return _key = key;
  }

  /// Returns whether to go on.
  Future<bool> _tell(PushSubscriptionDto browser) async {
    final turn = _turn;
    final waiting = _waiting;
    final spoken = language();
    final result = await _repository.startNotices(
      OrderNoticesRequest(
        tokens: _tokens.load(),
        browser: browser,
        language: spoken,
      ),
    );
    if (isClosed) {
      return false;
    }
    if (turn != _turn) {
      return true; // The guest has tapped since then.
    }
    switch (result) {
      case Ok():
        _told = waiting;
        _toldIn = spoken;
        return true;
      case Err(error: ApiError(code: .validationFailed)):
        // The server cannot send anything to this browser.
        _browser = null;
        await _device.unsubscribe();
        if (!_isStale(turn)) {
          _show(_off(wasRefused: true));
        }
        return false;
      case Err():
        _show(const OrderNoticesUnsure());
        return false;
    }
  }

  /// Shows [state], unless the last order has become ready while that was on its
  /// way.
  void _show(OrderNotices state) =>
      emit(_waiting.isEmpty ? const OrderNoticesHidden() : state);

  OrderNotices _off({bool wasRefused = false}) => switch (_device.support) {
    .ready => OrderNoticesOff(wasRefused: wasRefused),
    final support => OrderNoticesUnsupported(support),
  };

  bool _isStale(int turn) => isClosed || turn != _turn;
}
