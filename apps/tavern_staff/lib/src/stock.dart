import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart' show printPage;
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_stock/tavern_stock.dart';

/// What the venue has in stock. Everyone counts it, and admins say what there
/// is to count.
class Stock extends StatelessWidget {
  /// Creates the section. It needs a [StockRepository] above it.
  const Stock({required this.venueName, super.key});

  /// Goes on the printed shopping lists.
  final String venueName;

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
        builder: (_, isAdmin) => StockScreen(
          isAdmin: isAdmin,
          venueName: venueName,
          onPrint: printPage,
        ),
      ),
    );
  }
}
