import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/events_admin_cubit.dart';
import '../photos/photo_picker.dart';
import 'event_form.dart';
import 'events_admin_controls.dart';
import 'events_admin_strings.dart';
import 'gallery_section.dart';
import 'photo_upload.dart';

/// The venue's events and photo galleries, for admins.
///
/// Needs an [EventsAdminCubit] above it.
class EventsAdminScreen extends StatefulWidget {
  /// Creates the screen.
  const EventsAdminScreen({
    required this.picker,
    super.key,
    this.clock = DateTime.now,
  });

  /// Finds photos on the device.
  final PhotoPicker picker;

  /// Tells the time at the venue.
  final DateTime Function() clock;

  @override
  State<EventsAdminScreen> createState() => _EventsAdminScreenState();
}

class _EventsAdminScreenState extends State<EventsAdminScreen> {
  /// The gallery that is open, if any.
  String? _gallery;

  @override
  Widget build(BuildContext context) {
    final strings = EventsAdminStrings.of(context);
    return EventsLoaded(
      builder: (context, all) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: _gallery == null
              ? _list(context, strings, all)
              : GalleryView(
                  gallery: all.galleries
                      .where((gallery) => gallery.id == _gallery)
                      .firstOrNull,
                  picker: widget.picker,
                  onClose: () => setState(() => _gallery = null),
                ),
        ),
      ),
    );
  }

  Widget _list(
    BuildContext context,
    EventsAdminStrings strings,
    EventsDto all,
  ) {
    final now = widget.clock();
    final (past, coming) = (<EventDto>[], <EventDto>[]);
    for (final event in all.events) {
      (event.time.isOverAt(now) ? past : coming).add(event);
    }
    Widget row(EventDto event) => _EventRow(
      key: ValueKey('event ${event.id}'),
      event: event,
      now: now,
      picker: widget.picker,
    );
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
        const SizedBox(height: 24),
        SectionHeader(
          title: strings.galleries,
          actions: [
            eventsControl(
              'add_gallery',
              (key) => FilledButton.icon(
                key: key,
                icon: const Icon(Icons.add),
                label: Text(strings.addGallery),
                onPressed: () => editGallery(context),
              ),
            ),
          ],
        ),
        if (all.galleries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(strings.noGalleries, textAlign: .center),
          ),
        for (final gallery in all.galleries)
          GalleryRow(
            key: ValueKey('gallery ${gallery.id}'),
            gallery: gallery,
            onOpen: () => setState(() => _gallery = gallery.id),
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

enum _Action { edit, choosePhoto, removePhoto, delete }

class _EventRow extends StatelessWidget {
  const _EventRow({
    required this.event,
    required this.now,
    required this.picker,
    super.key,
  });

  final EventDto event;
  final DateTime now;
  final PhotoPicker picker;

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
              leading: PhotoThumbnail(photo: event.photo),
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
                (
                  _Action.choosePhoto,
                  Icons.add_a_photo_outlined,
                  strings.choosePhoto,
                ),
                if (event.photo != null)
                  (
                    _Action.removePhoto,
                    Icons.hide_image_outlined,
                    strings.removePhoto,
                  ),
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

  Future<void> _act(BuildContext context, _Action action) {
    final strings = EventsAdminStrings.of(context);
    return switch (action) {
      .edit => editEvent(context, now: now, event: event),
      .choosePhoto => uploadPhotos(
        context,
        picker,
        id: event.id,
        isMultiple: false,
        send: (events, request) => events.setEventPhoto(request),
      ),
      .removePhoto => switch (event.photo) {
        null => Future.value(), // It went while the menu was open.
        final photo => deleteAfterAsking(
          context,
          name: strings.photo(1),
          text: strings.deletePhotoQuestion,
          delete: (events) => events.deletePhoto(photo.id),
        ),
      },
      .delete => deleteAfterAsking(
        context,
        name: event.title.resolve(strings.name),
        text: strings.deleteEventQuestion,
        delete: (events) => events.deleteEvent(event.id),
      ),
    };
  }
}
