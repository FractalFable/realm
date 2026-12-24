import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/events_admin_cubit.dart';
import '../repositories/event_admin_repository.dart';
import 'events_admin_strings.dart';

/// Builds a control whose key is also its identifier for tests and previews.
Widget eventsControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_events_admin_$id',
  child: build(ValueKey('tavern_events_admin_$id')),
);

/// Says [text] at the bottom of the screen, instead of what is there.
void say(ScaffoldMessengerState messenger, String text) => messenger
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Deletes what is called [name] with [delete], if the person is sure. Says in
/// [text] what that does. Returns whether it is gone.
///
/// Needs an [EventsAdminCubit] above [context].
Future<bool> deleteAfterAsking(
  BuildContext context, {
  required String name,
  required String text,
  required Future<ApiResult<void>> Function(EventAdminRepository events) delete,
}) async {
  final strings = EventsAdminStrings.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final cubit = context.read<EventsAdminCubit>();
  if (!await _confirmDelete(context, name: name, text: text)) {
    return false;
  }
  final result = await cubit.change(delete);
  // The app checks who is signed in after a refusal, and these buttons go.
  if (result.errorOrNull case final error? when !isRefusal(error)) {
    say(messenger, strings.explain(error));
  }
  return result.isOk;
}

/// Asks whether to delete what is called [name], after saying in [text] what
/// that does.
Future<bool> _confirmDelete(
  BuildContext context, {
  required String name,
  required String text,
}) async {
  final isSure = await showDialog<bool>(
    context: context,
    builder: (context) {
      final strings = EventsAdminStrings.of(context);
      return AlertDialog(
        key: const ValueKey('tavern_events_admin_delete_dialog'),
        scrollable: true,
        title: Text('${strings.delete}: $name'),
        content: Text(text),
        actions: [
          eventsControl(
            'cancel_button',
            (key) => TextButton(
              key: key,
              onPressed: () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          eventsControl(
            'confirm_button',
            (key) => FilledButton(
              key: key,
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.delete),
            ),
          ),
        ],
      );
    },
  );
  return isSure ?? false;
}

/// Shows what [builder] makes of the events, or why they are not there.
class EventsLoaded extends StatelessWidget {
  /// Creates a view. It needs an [EventsAdminCubit] above it.
  const EventsLoaded({required this.builder, super.key});

  /// Draws the events.
  final Widget Function(BuildContext context, EventsDto all) builder;

  @override
  Widget build(BuildContext context) {
    final strings = EventsAdminStrings.of(context);
    return switch (context.watch<EventsAdminCubit>().state) {
      EventsAdminLoading() => Center(
        child: CircularProgressIndicator(semanticsLabel: strings.loading),
      ),
      EventsAdminFailure(:final error) => Center(
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(strings.explain(error), textAlign: .center),
            eventsControl(
              'retry_button',
              (key) => FilledButton(
                key: key,
                onPressed: context.read<EventsAdminCubit>().load,
                child: Text(strings.retry),
              ),
            ),
          ],
        ),
      ),
      EventsAdminReady(:final all) => builder(context, all),
    };
  }
}
