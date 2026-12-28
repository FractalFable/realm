import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart' show PushKeyDto;
import 'package:tavern_push_device/tavern_push_device.dart';

import '../repositories/notification_repository.dart';

/// Whether this device gets notifications.
@immutable
sealed class NotificationsState {
  const NotificationsState();
}

/// Nobody knows yet, or nobody is signed in.
final class NotificationsLoading extends NotificationsState {
  /// Creates a loading state.
  const NotificationsLoading();
}

/// The server did not say, or does not know this device yet.
final class NotificationsFailure extends NotificationsState {
  /// Creates a failure caused by [error].
  const NotificationsFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is NotificationsFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The server cannot send notifications.
final class NotificationsNotOffered extends NotificationsState {
  /// Creates the state.
  const NotificationsNotOffered();
}

/// This device cannot show notifications.
final class NotificationsUnsupported extends NotificationsState {
  /// Creates the state for a device with this [support].
  const NotificationsUnsupported(this.support);

  /// Why not. Never [PushSupport.ready].
  final PushSupport support;

  @override
  bool operator ==(Object other) =>
      other is NotificationsUnsupported && other.support == support;

  @override
  int get hashCode => support.hashCode;
}

/// The person can turn them on.
final class NotificationsOff extends NotificationsState {
  /// Creates the state.
  const NotificationsOff({this.wasRefused = false, this.error});

  /// Whether the person or the browser has just said no.
  final bool wasRefused;

  /// Why the server has just not turned them on, or `null`.
  final ApiError? error;

  @override
  bool operator ==(Object other) =>
      other is NotificationsOff &&
      other.wasRefused == wasRefused &&
      other.error == error;

  @override
  int get hashCode => Object.hash(wasRefused, error);
}

/// They are being turned on or off.
final class NotificationsChanging extends NotificationsState {
  /// Creates the state.
  const NotificationsChanging({required this.isTurningOn});

  /// Whether they will be on.
  final bool isTurningOn;

  @override
  bool operator ==(Object other) =>
      other is NotificationsChanging && other.isTurningOn == isTurningOn;

  @override
  int get hashCode => isTurningOn.hashCode;
}

/// This device gets notifications.
final class NotificationsOn extends NotificationsState {
  /// Creates the state.
  const NotificationsOn();
}

/// Turns notifications on and off on this device.
///
/// The browser remembers that they are on, and the server only as long as the
/// person is signed in. So call [start] after every sign-in, which tells the
/// server again, and [stop] when nobody is signed in any more.
class NotificationsCubit extends Cubit<NotificationsState> {
  /// Creates a cubit that waits for [start]. It calls [onRefused] when the
  /// server no longer accepts the person.
  NotificationsCubit(this._repository, this._device, {required this.onRefused})
    : super(const NotificationsLoading());

  final NotificationRepository _repository;
  final PushDevice _device;

  /// Called when the server refuses the person.
  final void Function() onRefused;

  String? _publicKey;

  /// Goes up when the person changes, so that late answers can be dropped.
  int _turn = 0;

  Timer? _retry;

  /// Finds out whether notifications are on, and if so tells the server.
  Future<void> start() async {
    if (isClosed) {
      return;
    }
    emit(const NotificationsLoading());
    await _start();
  }

  Future<void> _start() async {
    _retry?.cancel();
    final turn = ++_turn;
    final PushKeyDto key;
    switch (await _repository.key()) {
      case Ok(:final value):
        key = value;
      case Err(:final error):
        _fail(turn, error);
        return;
    }
    if (_isStale(turn)) {
      return;
    }
    final publicKey = _publicKey = key.publicKey;
    if (publicKey == null) {
      emit(const NotificationsNotOffered());
      return;
    }
    final subscription = await _device.resume(publicKey);
    if (_isStale(turn)) {
      return;
    }
    if (subscription == null) {
      emit(_off());
      return;
    }
    final result = await _repository.subscribe(subscription);
    if (result case Err(:final error)) {
      _fail(turn, error);
    } else if (!_isStale(turn)) {
      emit(const NotificationsOn());
    }
  }

  /// Forgets the person. The server has its own rules for when it stops.
  void stop() {
    _turn++;
    _retry?.cancel();
    if (!isClosed) {
      emit(const NotificationsLoading());
    }
  }

  /// Turns notifications on. Call it straight from the person's tap, because
  /// the browser then asks them.
  Future<void> turnOn() async {
    final publicKey = _publicKey;
    if (isClosed || state is! NotificationsOff || publicKey == null) {
      return;
    }
    final turn = _turn;
    final asking = _device.subscribe(publicKey);
    emit(const NotificationsChanging(isTurningOn: true));
    final subscription = await asking;
    if (_isStale(turn)) {
      return;
    }
    if (subscription == null) {
      emit(_off(wasRefused: true));
      return;
    }
    final result = await _repository.subscribe(subscription);
    final error = result.errorOrNull;
    // The next person may have it on by now.
    if (error != null && turn == _turn) {
      await _device.unsubscribe();
    }
    if (!_isStale(turn)) {
      emit(error == null ? const NotificationsOn() : _off(error: error));
    }
    _reportRefusal(turn, error);
  }

  /// Turns notifications off.
  Future<void> turnOff() async {
    if (isClosed || state is! NotificationsOn) {
      return;
    }
    final turn = _turn;
    emit(const NotificationsChanging(isTurningOn: false));
    // From here on nothing arrives. If the server does not hear of it, the
    // push service will tell it.
    await _device.unsubscribe();
    final result = await _repository.unsubscribe();
    if (!_isStale(turn)) {
      emit(_off());
    }
    _reportRefusal(turn, result.errorOrNull);
  }

  void _fail(int turn, ApiError error) {
    if (!_isStale(turn)) {
      emit(NotificationsFailure(error));
      if (error.code != .unauthorized) {
        // A display in the kitchen has no button for this.
        _retry = Timer(const Duration(seconds: 30), () => unawaited(_start()));
      }
    }
    _reportRefusal(turn, error);
  }

  NotificationsState _off({bool wasRefused = false, ApiError? error}) =>
      switch (_device.support) {
        .ready => NotificationsOff(wasRefused: wasRefused, error: error),
        final support => NotificationsUnsupported(support),
      };

  /// Also after closing, but not if it was about the person before.
  void _reportRefusal(int turn, ApiError? error) {
    if (turn == _turn && error?.code == .unauthorized) {
      onRefused(); // Last, because it may close this cubit.
    }
  }

  bool _isStale(int turn) => isClosed || turn != _turn;

  @override
  Future<void> close() {
    _retry?.cancel();
    return super.close();
  }
}
