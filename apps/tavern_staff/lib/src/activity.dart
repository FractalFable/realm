import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:tavern_activity/tavern_activity.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';

/// Who gave discounts, removed something, or gave money back, for admins.
class Activity extends StatelessWidget {
  /// Creates the section. It needs an [ActivityRepository] above it.
  const Activity({super.key});

  @override
  Widget build(BuildContext context) {
    // Answers can come after the admin has left this section.
    final sessions = context.read<SessionCubit>();
    return BlocProvider(
      create: (context) {
        final activity = ActivityCubit(
          context.read<ActivityRepository>(),
          onRefused: () => unawaited(sessions.refresh()),
        );
        unawaited(activity.load());
        return activity;
      },
      child: const ActivityScreen(),
    );
  }
}
