import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_ui/realm_ui.dart' show printPage;
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_cash_reports/tavern_cash_reports.dart';

/// Where staff count their cash at the end of a shift.
class CashUp extends StatelessWidget {
  /// Creates the section. It needs a [CashReportRepository] above it.
  const CashUp({required this.venueName, super.key});

  /// Goes on the printed reports.
  final String venueName;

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
        final reports = CashReportsCubit(
          context.read<CashReportRepository>(),
          onRefused: () => unawaited(sessions.refresh()),
        );
        unawaited(reports.load());
        return reports;
      },
      child: CashReportsScreen(
        ownId: session.session.accountId,
        venueName: venueName,
        onPrint: printPage,
      ),
    );
  }
}
