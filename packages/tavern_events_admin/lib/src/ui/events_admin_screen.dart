import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/events_admin_cubit.dart';
import 'event_form.dart';
import 'events_admin_controls.dart';
import 'events_admin_strings.dart';

/// The venue's events, for admins.
///
/// Needs an [EventsAdminCubit] above it.
class EventsAdminScreen extends StatelessWidget {
  /// Creates the screen.
  const EventsAdminScreen({super.key, this.clock = DateTime.now});

  /// Tells the time at the venue.
  final DateTime Function() clock;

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
      EventsAdminReady(:final all) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: _list(context, strings, all),
        ),
      ),
    };
  }

  Widget _list(
    BuildContext context,
    EventsAdminStrings strings,
    EventsDto all,
  ) {
    final now = clock();
    final (past, coming) = (<EventDto>[], <EventDto>[]);
    for (final event in all.events) {
      (event.time.isOverAt(now) ? past : coming).add(event);
    }
    Widget row(EventDto event) =>
        _EventRow(key: ValueKey('event ${event.id}'), event: event, now: now);
    return ListView(
      children: [
        SectionHeader(
          title: strings.events,
          actions: [
            eventsControl(
              'refresh_button',
              (key) => IconButton(
                key: key,
                tooltip: strings.refresh,
                icon: const Icon(Icons.refresh),
                onPressed: () => _refresh(context),
              ),
            ),
            eventsControl(
              'add_button',
              (key) => FilledButton.icon(
                key: key,
                icon: const Icon(Icons.add),
                label: Text(strings.addEvent),
                onPressed: () => editEvent(context, now: now),
              ),
            ),
          ],
        ),
        if (coming.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(strings.noEvents, textAlign: .center),
          ),
        ...coming.map(row),
        if (past.isNotEmpty)
          eventsControl(
            'past',
            (key) => ExpansionTile(
              key: key,
              tilePadding: const EdgeInsets.symmetric(horizontal: 8),
              title: Text('${strings.past} (${past.length})'),
              children: past.reversed.map(row).toList(),
            ),
          ),
      ],
    );
  }

  Future<void> _refresh(BuildContext context) async {
    final strings = EventsAdminStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final error = await context.read<EventsAdminCubit>().refresh();
    if (error != null && !isRefusal(error)) {
      say(messenger, strings.explain(error));
    }
  }
}

/// The title of a part of the screen, with what can be done there.
class SectionHeader extends StatelessWidget {
  /// Creates a header.
  const SectionHeader({required this.title, required this.actions, super.key});

  /// What the part shows.
  final String title;

  /// Its buttons.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: .spaceBetween,
    crossAxisAlignment: .center,
    spacing: 16,
    children: [
      Semantics(
        header: true,
        child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
      ),
      Row(mainAxisSize: .min, spacing: 8, children: actions),
    ],
  );
}

enum _Action { edit, delete }

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event, required this.now, super.key});

  final EventDto event;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final strings = EventsAdminStrings.of(context);
    final title = event.title.resolve(strings.name);
    return Row(
      children: [
        Expanded(
          child: eventsControl(
            'open_${event.id}',
            (key) => ListTile(
              key: key,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              title: Text(title),
              subtitle: Text(
                [
                  strings.time(event.time),
                  if (!event.isPublished) strings.hidden,
                ].join('\n'),
              ),
              onTap: () => editEvent(context, now: now, event: event),
            ),
          ),
        ),
        eventsControl(
          'menu_${event.id}',
          (key) => PopupMenuButton<_Action>(
            key: key,
            tooltip: '${strings.actions}: $title',
            onSelected: (action) => _act(context, action),
            itemBuilder: (_) => [
              for (final (action, icon, label) in [
                (_Action.edit, Icons.edit_outlined, strings.edit),
                (_Action.delete, Icons.delete_outlined, strings.delete),
              ])
                PopupMenuItem(
                  key: ValueKey('tavern_events_admin_${action.name}'),
                  value: action,
                  child: Semantics(
                    identifier: 'tavern_events_admin_${action.name}',
                    child: Row(
                      spacing: 12,
                      children: [
                        Icon(icon),
                        Flexible(child: Text(label)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _act(BuildContext context, _Action action) async {
    if (action == .edit) {
      return await editEvent(context, now: now, event: event);
    }
    final strings = EventsAdminStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final cubit = context.read<EventsAdminCubit>();
    if (!await confirmDelete(
      context,
      name: event.title.resolve(strings.name),
      text: strings.deleteEventQuestion,
    )) {
      return;
    }
    final result = await cubit.change((events) => events.deleteEvent(event.id));
    // The app checks who is signed in after a refusal, and these buttons go.
    if (result.errorOrNull case final error? when !isRefusal(error)) {
      say(messenger, strings.explain(error));
    }
  }
}
