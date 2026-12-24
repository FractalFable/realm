import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_stock/tavern_stock.dart';

/// What the venue has in stock. Everyone counts it, and admins say what there
/// is to count.
class Stock extends StatelessWidget {
  /// Creates the section. It needs a [StockRepository] above it.
  const Stock({super.key});

  @override
  Widget build(BuildContext context) {
    // Answers can come after the person has left this section.
    final sessions = context.read<SessionCubit>();
    return BlocProvider(
      create: (context) => StockCubit(
        context.read<StockRepository>(),
        onRefused: () => unawaited(sessions.refresh()),
      )..start(),
      child: BlocSelector<SessionCubit, SessionState, bool>(
        selector: (state) => state is SignedIn && state.session.role == .admin,
        builder: (_, isAdmin) => StockScreen(isAdmin: isAdmin),
      ),
    );
  }
}
