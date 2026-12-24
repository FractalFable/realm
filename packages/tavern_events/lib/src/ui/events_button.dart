import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/events_cubit.dart';
import 'events_page.dart';
import 'events_strings.dart';
import 'every_minute.dart';

/// Opens the venue's events and photos.
///
/// Needs an [EventsCubit] above the navigator. Takes no space while there is
/// nothing to show.
class EventsButton extends StatefulWidget {
  /// Creates the button in the language [languageCode].
  const EventsButton({
    required this.languageCode,
    super.key,
    this.clock = DateTime.now,
  });

  /// Language of the texts, such as `sl`.
  final String languageCode;

  /// Tells the time, for guests at the venue.
  final DateTime Function() clock;

  @override
  State<EventsButton> createState() => _EventsButtonState();
}

class _EventsButtonState extends State<EventsButton> with EveryMinute {
  @override
  Widget build(BuildContext context) {
    final strings = EventsStrings.fromCode(widget.languageCode);
    final all = context.watch<EventsCubit>().state;
    final hasEvents = upcoming(all, widget.clock()).isNotEmpty;
    final hasPhotos = all?.galleries.isNotEmpty ?? false;
    if (!hasEvents && !hasPhotos) {
      return const SizedBox.shrink();
    }
    return Semantics(
      identifier: 'tavern_events_button',
      child: TextButton.icon(
        key: const ValueKey('tavern_events_button'),
        icon: Icon(
          hasEvents ? Icons.celebration_outlined : Icons.photo_library_outlined,
        ),
        label: Text(switch ((hasEvents, hasPhotos)) {
          (true, true) => strings.eventsAndPhotos,
          (true, false) => strings.events,
          _ => strings.photos,
        }),
        onPressed: _open,
      ),
    );
  }

  void _open() {
    // The menu may have been open for days.
    unawaited(context.read<EventsCubit>().load());
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            EventsPage(languageCode: widget.languageCode, clock: widget.clock),
      ),
    );
  }
}

/// The events in [all] that are not over at [now].
List<EventDto> upcoming(EventsDto? all, DateTime now) => [
  for (final event in all?.events ?? const <EventDto>[])
    if (!event.time.isOverAt(now)) event,
];
