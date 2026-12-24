import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_statistics/tavern_statistics.dart';

/// How much the venue sells, for admins.
class Statistics extends StatelessWidget {
  /// Creates the section. It needs a [StatisticsRepository] above it.
  const Statistics({super.key});

  @override
  Widget build(BuildContext context) {
    // Answers can come after the admin has left this section.
    final sessions = context.read<SessionCubit>();
    return BlocProvider(
      create: (context) {
        final statistics = StatisticsCubit(
          context.read<StatisticsRepository>(),
          now: DateTime.now(),
          onRefused: () => unawaited(sessions.refresh()),
        );
        unawaited(statistics.load());
        return statistics;
      },
      child: const StatisticsScreen(),
    );
  }
}
