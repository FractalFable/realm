import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/events_cubit.dart';
import 'events_button.dart';
import 'events_strings.dart';
import 'every_minute.dart';
import 'photo_viewer.dart';

/// Everything the venue has published: first what is coming, then the photos.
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
    final galleries = all?.galleries ?? const <GalleryDto>[];
    return RealmPage(
      topBar: RealmTopBar(
        leading: Semantics(
          identifier: 'tavern_events_back_button',
          child: RealmIconButton(
            key: const ValueKey('tavern_events_back_button'),
            tooltip: strings.back,
            icon: const Icon(RealmIcons.arrowLeft),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        title: Text(switch ((events.isEmpty, galleries.isEmpty)) {
          (false, true) => strings.events,
          (true, false) => strings.photos,
          _ => strings.eventsAndPhotos,
        }),
      ),
      child: events.isEmpty && galleries.isEmpty
          ? Center(child: Text(strings.nothing))
          : LayoutBuilder(
              builder: (context, constraints) => CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: .symmetric(
                      vertical: 16,
                      horizontal: max(
                        16,
                        (constraints.maxWidth - _maxWidth) / 2,
                      ),
                    ),
                    // Builds only what is on the screen, so that the browser
                    // does not fetch hundreds of photos at once.
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverList.separated(
                          itemCount: events.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 16),
                          itemBuilder: (_, index) => _EventCard(
                            key: ValueKey(events[index].id),
                            event: events[index],
                            time: strings.time(events[index].time, now),
                            languageCode: widget.languageCode,
                          ),
                        ),
                        for (final gallery in galleries)
                          ..._gallery(context, gallery),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  List<Widget> _gallery(BuildContext context, GalleryDto gallery) {
    final title = gallery.title.resolve(widget.languageCode);
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 24, bottom: 12),
          child: Semantics(
            header: true,
            child: Text(title, style: context.texts.heading),
          ),
        ),
      ),
      SliverGrid.builder(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 180,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemCount: gallery.photos.length,
        itemBuilder: (_, index) => _PhotoButton(
          title: title,
          photos: gallery.photos,
          index: index,
          languageCode: widget.languageCode,
          isSmall: true,
        ),
      ),
    ];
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
    final title = event.title.resolve(languageCode);
    return RealmCard(
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          if (event.photo case final photo?)
            AspectRatio(
              // Its own shape, unless it would fill the screen.
              aspectRatio: max(photo.width / photo.height, 4 / 3),
              child: _PhotoButton(
                title: title,
                photos: [photo],
                index: 0,
                languageCode: languageCode,
                isSmall: false,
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
                  style: context.texts.label.copyWith(
                    color: context.colors.brand,
                  ),
                ),
                Semantics(
                  header: true,
                  child: Text(title, style: context.texts.heading),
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

/// One of [photos], cut to fit. Shows all of it when tapped.
class _PhotoButton extends StatelessWidget {
  const _PhotoButton({
    required this.title,
    required this.photos,
    required this.index,
    required this.languageCode,
    required this.isSmall,
  });

  final String title;
  final List<PhotoDto> photos;
  final int index;
  final String languageCode;
  final bool isSmall;

  @override
  Widget build(BuildContext context) {
    final strings = EventsStrings.fromCode(languageCode);
    final id = photos[index].id;
    return MergeSemantics(
      child: Semantics(
        identifier: 'tavern_events_photo_$id',
        label: strings.photo(title, index + 1, photos.length),
        child: RealmPressable.builder(
          key: ValueKey('tavern_events_photo_$id'),
          onPressed: () => showPhotos(
            context,
            title: title,
            photos: photos,
            first: index,
            languageCode: languageCode,
          ),
          builder: (context, states) => PressTint(
            states: states,
            corners: isSmall ? Leaf.small : .zero,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.colors.sunken,
                borderRadius: isSmall ? Leaf.small : null,
                image: DecorationImage(
                  image: NetworkImage(
                    '${context.read<EventsCubit>().photoUrl(id, isSmall: isSmall)}',
                  ),
                  fit: .cover,
                  // The label stays, and the color behind it.
                  onError: (_, _) {},
                ),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }
}
