import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_events_admin/tavern_events_admin.dart';

/// The events and photos that guests see, for admins.
class EventPublishing extends StatelessWidget {
  /// Creates the section. It needs an [EventAdminRepository] and a
  /// [PhotoPicker] above it.
  const EventPublishing({super.key});

  @override
  Widget build(BuildContext context) {
    // Answers can come after the admin has left this section.
    final sessions = context.read<SessionCubit>();
    return BlocProvider(
      create: (context) {
        final events = EventsAdminCubit(
          context.read<EventAdminRepository>(),
          onRefused: () => unawaited(sessions.refresh()),
        );
        unawaited(events.load());
        return events;
      },
      child: EventsAdminScreen(picker: context.read<PhotoPicker>()),
    );
  }
}
