import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_checklists/tavern_checklists.dart';
import 'package:tavern_reservations_admin/tavern_reservations_admin.dart';
import 'package:tavern_songs_admin/tavern_songs_admin.dart';

/// Follows the checklists in every section of the app, so that the badge on
/// their section is right. It needs a [ChecklistRepository] above it.
class ChecklistKeeper extends StatelessWidget {
  /// Creates the listener around [child].
  const ChecklistKeeper({required this.child, super.key});

  /// What can show a [ChecklistsScreen].
  final Widget child;

  @override
  Widget build(BuildContext context) => BlocProvider(
    lazy: false,
    create: (context) {
      // Answers can come after the person has signed out.
      final sessions = context.read<SessionCubit>();
      return ChecklistsCubit(
        context.read<ChecklistRepository>(),
        onRefused: () => unawaited(sessions.refresh()),
      )..start();
    },
    child: child,
  );
}

/// The icon of the checklists, with how many are not done.
class ChecklistsIcon extends StatelessWidget {
  /// Creates the icon.
  const ChecklistsIcon({required this.icon, super.key});

  /// What it looks like while nothing is due.
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final count = context.select<ChecklistsCubit, int>(
      (cubit) => cubit.state.waiting,
    );
    return Badge.count(
      key: const ValueKey('tavern_staff_waiting_checklists'),
      count: count,
      isLabelVisible: count > 0,
      child: Icon(icon),
    );
  }
}

/// The icon of "More" on a phone, with what waits in the sections behind it.
class MoreIcon extends StatelessWidget {
  /// Creates the icon.
  const MoreIcon({
    required this.hasSongs,
    required this.hasReservations,
    super.key,
  });

  /// Whether the venue takes song requests.
  final bool hasSongs;

  /// Whether guests can ask for a table.
  final bool hasReservations;

  @override
  Widget build(BuildContext context) {
    final checklists = context.select<ChecklistsCubit, int>(
      (cubit) => cubit.state.waiting,
    );
    final songs = hasSongs
        ? context.select<SongRequestsCubit, int>((cubit) => cubit.state.waiting)
        : 0;
    final reservations = hasReservations
        ? context.select<StaffReservationsCubit, int>(
            (cubit) => cubit.state.waiting,
          )
        : 0;
    final count = checklists + songs + reservations;
    return Badge.count(
      key: const ValueKey('tavern_staff_waiting_more'),
      count: count,
      isLabelVisible: count > 0,
      child: const Icon(Icons.more_horiz),
    );
  }
}
