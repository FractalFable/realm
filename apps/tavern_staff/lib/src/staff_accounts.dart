import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_staff_admin/tavern_staff_admin.dart';

/// The staff list, once the admin has confirmed their password.
class StaffAccounts extends StatelessWidget {
  /// Creates the section. It needs a [StaffRepository] above it.
  const StaffAccounts({super.key});

  @override
  Widget build(BuildContext context) {
    // Answers can come after the admin has left this section.
    final sessions = context.read<SessionCubit>();
    void refresh() => unawaited(sessions.refresh());
    return ConfirmedAdminGate(
      child: BlocProvider(
        create: (context) {
          final staff = StaffListCubit(
            context.read<StaffRepository>(),
            onRefused: refresh,
          );
          unawaited(staff.load());
          return staff;
        },
        child: Builder(
          builder: (context) {
            final state = sessions.state;
            if (state is! SignedIn) {
              return const SizedBox.shrink();
            }
            return StaffAdminScreen(
              ownId: state.session.accountId,
              inviteLink: (token) => Uri.base.resolve('#/invite/$token'),
              onOwnNameChanged: () => unawaited(sessions.refreshName()),
              // This screen has to be hidden after the new time too.
              onIdleLimitChanged: refresh,
            );
          },
        ),
      ),
    );
  }
}
