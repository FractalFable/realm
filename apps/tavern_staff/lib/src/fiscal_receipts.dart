import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_fiscal/tavern_fiscal.dart';

import 'staff_texts.dart';

/// Follows the fiscal receipts in every section of the app, so that staff hear
/// of one that needs them. It needs a [FiscalRepository] above it.
class FiscalKeeper extends StatelessWidget {
  /// Creates the keeper around [child].
  const FiscalKeeper({required this.child, super.key});

  /// What can show a [FiscalReceiptsScreen].
  final Widget child;

  @override
  Widget build(BuildContext context) => BlocProvider(
    lazy: false,
    create: (context) {
      // Answers can come after the person has signed out.
      final sessions = context.read<SessionCubit>();
      return FiscalReceiptsCubit(
        context.read<FiscalRepository>(),
        onRefused: () => unawaited(sessions.refresh()),
      )..start();
    },
    child: child,
  );
}

/// Says how many receipts need a staff member, and leads there.
class FiscalNotice extends StatelessWidget {
  /// Creates the notice. It needs a [FiscalKeeper] above it.
  const FiscalNotice({required this.onOpen, super.key});

  /// Called to show the receipts.
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final count = switch (context.watch<FiscalReceiptsCubit>().state) {
      FiscalReceiptsReady(:final needsStaff) => needsStaff,
      _ => 0,
    };
    if (count == 0) {
      return const SizedBox.shrink();
    }
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      identifier: 'tavern_staff_fiscal_notice',
      liveRegion: true,
      child: Material(
        color: colors.errorContainer,
        child: ListTile(
          key: const ValueKey('tavern_staff_fiscal_notice'),
          textColor: colors.onErrorContainer,
          iconColor: colors.onErrorContainer,
          leading: const Icon(Icons.receipt_outlined),
          title: Text(
            '${context.staffText('Fiscal receipts that need you')}: $count',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpen,
        ),
      ),
    );
  }
}

/// The setup of the till, once the admin has confirmed their password.
class TillSetup extends StatelessWidget {
  /// Creates the screen. It needs a [FiscalRepository] above it.
  const TillSetup({super.key});

  @override
  Widget build(BuildContext context) {
    // Answers can come after the admin has left this section.
    final sessions = context.read<SessionCubit>();
    return ConfirmedAdminGate(
      child: BlocProvider(
        create: (context) {
          final setup = FiscalSetupCubit(
            context.read<FiscalRepository>(),
            onRefused: () => unawaited(sessions.refresh()),
          );
          unawaited(setup.load());
          return setup;
        },
        child: const FiscalSetupScreen(),
      ),
    );
  }
}
