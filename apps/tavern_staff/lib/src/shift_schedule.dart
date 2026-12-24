import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_shifts/tavern_shifts.dart';

/// The shift schedule. Everyone sees it, and admins plan it.
class ShiftSchedule extends StatelessWidget {
  /// Creates the section. It needs a [ShiftRepository] above it.
  const ShiftSchedule({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionCubit>().state;
    if (session is! SignedIn) {
      return const SizedBox.shrink();
    }
    // Answers can come after the person has left this section.
    final sessions = context.read<SessionCubit>();
    return BlocProvider(
      create: (context) {
        final shifts = ShiftsCubit(
          context.read<ShiftRepository>(),
          today: DateTime.now(),
          onRefused: () => unawaited(sessions.refresh()),
        );
        unawaited(shifts.load());
        return shifts;
      },
      child: ShiftsScreen(
        ownId: session.session.accountId,
        isAdmin: session.session.role == .admin,
      ),
    );
  }
}
