import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_bills/tavern_bills.dart';

/// Keeps the bills in every section of the app, so that a payment without an
/// answer is not forgotten when the waiter looks at something else. It needs a
/// [BillRepository] above it.
class BillKeeper extends StatelessWidget {
  /// Creates the keeper around [child].
  const BillKeeper({required this.child, super.key});

  /// What can show a [BillsScreen].
  final Widget child;

  @override
  Widget build(BuildContext context) => BlocProvider(
    lazy: false,
    create: (context) {
      // Answers can come after the person has signed out.
      final sessions = context.read<SessionCubit>();
      return BillsCubit(
        context.read<BillRepository>(),
        onRefused: () => unawaited(sessions.refresh()),
      )..start();
    },
    child: child,
  );
}
