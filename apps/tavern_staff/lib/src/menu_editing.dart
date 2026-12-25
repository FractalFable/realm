import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_menu_admin/tavern_menu_admin.dart';

/// The menu section, for everyone who is signed in.
class MenuEditing extends StatelessWidget {
  /// Creates the section. It needs a [MenuAdminRepository] above it.
  const MenuEditing({required this.hasOptions, super.key});

  /// Whether the venue uses choices and extras.
  final bool hasOptions;

  @override
  Widget build(BuildContext context) {
    // Answers can come after the person has left this section.
    final sessions = context.read<SessionCubit>();
    return BlocProvider(
      create: (context) {
        final menu = MenuAdminCubit(
          context.read<MenuAdminRepository>(),
          onRefused: () => unawaited(sessions.refresh()),
        );
        unawaited(menu.load());
        return menu;
      },
      child: BlocSelector<SessionCubit, SessionState, bool>(
        selector: (state) => state is SignedIn && state.session.role == .admin,
        builder: (_, isAdmin) =>
            MenuAdminScreen(isAdmin: isAdmin, hasOptions: hasOptions),
      ),
    );
  }
}
