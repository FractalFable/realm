import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/notifications_cubit.dart';
import 'notifications_strings.dart';

/// Turns notifications on this device on and off, or says why that is not
/// possible. Needs a [NotificationsCubit] above it.
class NotificationsCard extends StatelessWidget {
  /// Creates the card.
  const NotificationsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = NotificationsStrings.of(context);
    final cubit = context.read<NotificationsCubit>();
    return Card.outlined(
      child: BlocBuilder<NotificationsCubit, NotificationsState>(
        builder: (context, state) => Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Semantics(
              identifier: 'tavern_notifications_switch',
              child: SwitchListTile(
                key: const ValueKey('tavern_notifications_switch'),
                secondary: const Icon(Icons.notifications_outlined),
                title: Text(strings.title),
                subtitle: Text(strings.intro),
                value: switch (state) {
                  NotificationsOn() => true,
                  NotificationsChanging(:final isTurningOn) => isTurningOn,
                  _ => false,
                },
                onChanged: switch (state) {
                  NotificationsOn() => (_) => cubit.turnOff(),
                  // Straight from the tap, or the browser may not ask.
                  NotificationsOff() => (_) => cubit.turnOn(),
                  _ => null,
                },
              ),
            ),
            if (_note(state, strings) case final note?)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    note,
                    key: const ValueKey('tavern_notifications_note'),
                  ),
                ),
              ),
            if (state is NotificationsFailure)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Semantics(
                  identifier: 'tavern_notifications_retry_button',
                  child: OutlinedButton(
                    key: const ValueKey('tavern_notifications_retry_button'),
                    onPressed: cubit.start,
                    child: Text(strings.retry),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String? _note(
    NotificationsState state,
    NotificationsStrings strings,
  ) => switch (state) {
    NotificationsLoading() || NotificationsChanging() => strings.loading,
    NotificationsFailure(:final error) ||
    NotificationsOff(:final error?) => strings.explain(error),
    NotificationsNotOffered() => strings.notOffered,
    NotificationsUnsupported(:final support) => strings.unsupported(support),
    NotificationsOff(wasRefused: true) => strings.refused,
    NotificationsOff() || NotificationsOn() => null,
  };
}
