import 'dart:math';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/events_cubit.dart';
import 'events_button.dart';
import 'events_strings.dart';
import 'every_minute.dart';

/// What is coming.
///
/// Needs an [EventsCubit] above it.
class EventsPage extends StatefulWidget {
  /// Creates the page in the language [languageCode].
  const EventsPage({
    required this.languageCode,
    required this.clock,
    super.key,
  });

  /// Language of the texts, such as `sl`.
  final String languageCode;

  /// Tells the time, for guests at the venue.
  final DateTime Function() clock;

  @override
  State<EventsPage> createState() => _EventsPageState();
}

class _EventsPageState extends State<EventsPage> with EveryMinute {
  static const _maxWidth = 720.0;

  @override
  Widget build(BuildContext context) {
    final strings = EventsStrings.fromCode(widget.languageCode);
    final all = context.watch<EventsCubit>().state;
    final now = widget.clock();
    final events = upcoming(all, now);
    return Scaffold(
      appBar: AppBar(
        leading: Semantics(
          identifier: 'tavern_events_back_button',
          child: IconButton(
            key: const ValueKey('tavern_events_back_button'),
            tooltip: strings.back,
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        title: Text(strings.events),
      ),
      body: events.isEmpty
          ? Center(child: Text(strings.nothing))
          : LayoutBuilder(
              builder: (context, constraints) => ListView.separated(
                padding: .symmetric(
                  vertical: 16,
                  horizontal: max(16, (constraints.maxWidth - _maxWidth) / 2),
                ),
                itemCount: events.length,
                separatorBuilder: (_, _) => const SizedBox(height: 16),
                itemBuilder: (_, index) => _EventCard(
                  key: ValueKey(events[index].id),
                  event: events[index],
                  time: strings.time(events[index].time, now),
                  languageCode: widget.languageCode,
                ),
              ),
            ),
    );
  }
}

class _EventCard extends StatelessWidget {
  const _EventCard({
    required this.event,
    required this.time,
    required this.languageCode,
    super.key,
  });

  final EventDto event;
  final String time;
  final String languageCode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = EventsStrings.fromCode(languageCode);
    final title = event.title.resolve(languageCode);
    return Card.outlined(
      margin: .zero,
      clipBehavior: .antiAlias,
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          if (event.photo case final photo?)
            AspectRatio(
              // Its own shape, unless it would fill the screen.
              aspectRatio: max(photo.width / photo.height, 4 / 3),
              child: Image.network(
                '${context.read<EventsCubit>().photoUrl(photo.id)}',
                fit: .cover,
                semanticLabel: strings.photo(title, 1, 1),
                errorBuilder: (_, _, _) => ColoredBox(
                  color: theme.colorScheme.surfaceContainerHighest,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: .start,
              spacing: 4,
              children: [
                Text(
                  time,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
                Semantics(
                  header: true,
                  child: Text(title, style: theme.textTheme.titleLarge),
                ),
                if (event.description case final description?)
                  Text(description.resolve(languageCode)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
