import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_order_board/tavern_order_board.dart';

/// Listens for orders and calls in every section of the app, so that a new one
/// rings also while somebody edits the menu. It needs an [OrderBoardRepository]
/// above it.
class OrderListener extends StatefulWidget {
  /// Creates the listener around [child].
  const OrderListener({
    required this.child,
    super.key,
    this.onRing = playChime,
  });

  /// What can show an [OrderBoardSection].
  final Widget child;

  /// Makes the sound.
  final void Function() onRing;

  @override
  State<OrderListener> createState() => _OrderListenerState();
}

class _OrderListenerState extends State<OrderListener> {
  bool _isSoundOn = true;

  void _setSound(bool isOn) {
    setState(() => _isSoundOn = isOn);
    if (isOn) {
      widget.onRing(); // So that the waiter knows how it sounds.
    }
  }

  @override
  Widget build(BuildContext context) => BlocProvider(
    lazy: false,
    create: (context) {
      // Answers can come after the person has signed out.
      final sessions = context.read<SessionCubit>();
      return OrderBoardCubit(
        context.read<OrderBoardRepository>(),
        onArrival: () {
          if (_isSoundOn) {
            widget.onRing();
          }
        },
        onRefused: () => unawaited(sessions.refresh()),
      )..start();
    },
    child: _Sound(isOn: _isSoundOn, onChanged: _setSound, child: widget.child),
  );
}

class _Sound extends InheritedWidget {
  const _Sound({
    required this.isOn,
    required this.onChanged,
    required super.child,
  });

  final bool isOn;
  final ValueChanged<bool> onChanged;

  @override
  bool updateShouldNotify(_Sound old) => old.isOn != isOn;
}

/// The orders section, for everyone who is signed in. It needs an
/// [OrderListener] above it.
class OrderBoardSection extends StatelessWidget {
  /// Creates the section.
  const OrderBoardSection({super.key});

  @override
  Widget build(BuildContext context) {
    final sound = context.dependOnInheritedWidgetOfExactType<_Sound>()!;
    return OrderBoardScreen(
      isSoundOn: sound.isOn,
      onSoundChanged: sound.onChanged,
    );
  }
}

/// The icon of the orders section, with how many new orders and calls wait.
class OrdersIcon extends StatelessWidget {
  /// Creates the icon.
  const OrdersIcon({required this.icon, super.key});

  /// What it looks like while nothing waits.
  final IconData icon;

  @override
  Widget build(BuildContext context) =>
      BlocSelector<OrderBoardCubit, OrderBoard, int>(
        selector: (board) => board.waiting,
        builder: (_, count) => Badge.count(
          key: const ValueKey('tavern_staff_new_orders'),
          count: count,
          isLabelVisible: count > 0,
          child: Icon(icon),
        ),
      );
}
