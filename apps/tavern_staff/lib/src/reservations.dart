import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_reservations_admin/tavern_reservations_admin.dart';

/// Listens for reservations in every section of the app, for the badge on their
/// section and for the floor view. It needs a [StaffReservationRepository]
/// above it.
class ReservationKeeper extends StatelessWidget {
  /// Creates the listener around [child], which does nothing unless [isOn].
  const ReservationKeeper({required this.isOn, required this.child, super.key});

  /// Whether guests can ask for a table.
  final bool isOn;

  /// What can show a [StaffReservationsScreen].
  final Widget child;

  @override
  Widget build(BuildContext context) => isOn
      ? BlocProvider(
          lazy: false,
          create: (context) {
            // Answers can come after the person has signed out.
            final sessions = context.read<SessionCubit>();
            return StaffReservationsCubit(
              context.read<StaffReservationRepository>(),
              onRefused: () => unawaited(sessions.refresh()),
            )..start();
          },
          child: child,
        )
      : child;
}

/// The icon of the reservations section, with how many guests wait for an
/// answer.
class ReservationsIcon extends StatelessWidget {
  /// Creates the icon.
  const ReservationsIcon({required this.icon, super.key});

  /// What it looks like while nobody waits.
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final count = context.select<StaffReservationsCubit, int>(
      (cubit) => cubit.state.waiting,
    );
    return Badge.count(
      key: const ValueKey('tavern_staff_waiting_reservations'),
      count: count,
      isLabelVisible: count > 0,
      child: Icon(icon),
    );
  }
}
