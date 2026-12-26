import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_bills/tavern_bills.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_order_board/tavern_order_board.dart';
import 'package:tavern_order_entry/tavern_order_entry.dart';
import 'package:tavern_venue_code/tavern_venue_code.dart';

import 'muted_sounds.dart';
import 'staff_texts.dart';
import 'station_display.dart';

/// Listens for orders and calls in every section of the app, so that a new one
/// rings also while somebody edits the menu. It needs an [OrderBoardRepository]
/// and [MutedSounds] above it.
class OrderListener extends StatelessWidget {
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
  Widget build(BuildContext context) => BlocProvider(
    lazy: false,
    create: (context) {
      // Answers can come after the person has signed out.
      final sessions = context.read<SessionCubit>();
      final muted = context.read<MutedSounds>();
      return OrderBoardCubit(
        context.read<OrderBoardRepository>(),
        onArrival: () {
          if (!muted.state.contains(_sound)) {
            onRing();
          }
        },
        onRefused: () => unawaited(sessions.refresh()),
      )..start();
    },
    child: _Ring(onRing: onRing, child: child),
  );
}

/// The name of the sound for new orders in [MutedSounds].
const _sound = 'orders';

class _Ring extends InheritedWidget {
  const _Ring({required this.onRing, required super.child});

  final void Function() onRing;

  @override
  bool updateShouldNotify(_Ring old) => old.onRing != onRing;
}

/// The orders section, for everyone who is signed in. It needs an
/// [OrderListener], an [OrderBoardRepository], a [BillsCubit], an
/// [OrderEntryCubit] and, with [hasVenueCode], a [VenueCodeRepository] above it.
class OrderBoardSection extends StatelessWidget {
  /// Creates the section.
  const OrderBoardSection({
    this.hasVenueCode = false,
    this.hasTakeaway = false,
    super.key,
  });

  /// Whether guests need a code to order at a table, which staff see here.
  final bool hasVenueCode;

  /// Whether guests can also order without a table, which staff can pause here.
  final bool hasTakeaway;

  @override
  Widget build(BuildContext context) {
    final ring = context.dependOnInheritedWidgetOfExactType<_Ring>()!;
    final muted = context.watch<MutedSounds>();
    // Answers can come after the person has left this section.
    final sessions = context.read<SessionCubit>();
    final board = OrderBoardScreen(
      header: _header(context),
      isSoundOn: !muted.state.contains(_sound),
      onSoundChanged: (isOn) {
        muted.set(_sound, isOn: isOn);
        if (isOn) {
          ring.onRing(); // So that the waiter knows how it sounds.
        }
      },
    );
    // Above the board, whose list drops what is out of sight.
    return hasVenueCode || hasTakeaway
        ? MultiBlocProvider(
            // An admin can turn either on or off at any time.
            key: ValueKey((hasVenueCode, hasTakeaway)),
            providers: [
              if (hasVenueCode)
                BlocProvider(
                  create: (context) => VenueCodeCubit(
                    context.read<VenueCodeRepository>(),
                    onRefused: () => unawaited(sessions.refresh()),
                  )..start(),
                ),
              if (hasTakeaway)
                BlocProvider(
                  create: (context) => TakeawayCubit(
                    context.read<OrderBoardRepository>(),
                    onRefused: () => unawaited(sessions.refresh()),
                  )..start(),
                ),
            ],
            child: board,
          )
        : board;
  }

  Widget _header(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OrderEntryButton(
            tables: context.watch<BillsCubit>().state.open?.tables,
          ),
          for (final (station, label, icon) in const [
            (PrepStation.bar, 'Bar display', Icons.local_bar_outlined),
            (
              PrepStation.kitchen,
              'Kitchen display',
              Icons.soup_kitchen_outlined,
            ),
          ])
            Semantics(
              identifier: 'tavern_staff_open_${station.name}',
              child: OutlinedButton.icon(
                key: ValueKey('tavern_staff_open_${station.name}'),
                icon: Icon(icon),
                label: Text(context.staffText(label)),
                onPressed: () => context.go(stationPath(station)),
              ),
            ),
        ],
      ),
      const SizedBox(height: 8),
      if (hasVenueCode) ...[const VenueCodeBar(), const SizedBox(height: 8)],
      if (hasTakeaway) ...[const TakeawayBar(), const SizedBox(height: 8)],
    ],
  );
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
