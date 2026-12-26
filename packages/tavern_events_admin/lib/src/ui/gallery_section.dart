import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_texts/tavern_texts.dart';

import '../cubit/events_admin_cubit.dart';
import '../photos/photo_picker.dart';
import 'event_form.dart';
import 'events_admin_controls.dart';
import 'events_admin_strings.dart';
import 'photo_upload.dart';
import 'save_dialog.dart';

/// Opens the form for [gallery], or for a new one.
///
/// Needs an [EventsAdminCubit] above [context].
Future<void> editGallery(BuildContext context, {GalleryDto? gallery}) {
  final cubit = context.read<EventsAdminCubit>();
  return showRealmDialog(
    context: context,
    canDismiss: false, // A stray tap would lose what is typed.
    builder: (_) => _GalleryForm(cubit: cubit, gallery: gallery),
  );
}

class _GalleryForm extends StatefulWidget {
  const _GalleryForm({required this.cubit, required this.gallery});

  final EventsAdminCubit cubit;
  final GalleryDto? gallery;

  @override
  State<_GalleryForm> createState() => _GalleryFormState();
}

class _GalleryFormState extends State<_GalleryForm> {
  late final _languages = widget.cubit.languages;
  late final _title = TextEditors(widget.gallery?.title);
  late bool _isPublished = widget.gallery?.isPublished ?? true;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = EventsAdminStrings.of(context);
    return SaveDialog(
      title: widget.gallery == null ? strings.addGallery : strings.editGallery,
      send: () => widget.cubit.change(
        (events) => events.saveGallery(
          .new(
            id: widget.gallery?.id,
            title: _title.value!,
            isPublished: _isPublished,
          ),
        ),
      ),
      fields: [
        ...titleFields(strings, _title, languages: _languages),
        MoreLanguages(
          prefix: 'tavern_events_admin',
          shown: _languages,
          onAdd: (language) => setState(() => _languages.add(language)),
        ),
        PublishedSwitch(
          value: _isPublished,
          onChanged: (value) => setState(() => _isPublished = value),
        ),
      ],
    );
  }
}

/// One gallery in the list.
class GalleryRow extends StatelessWidget {
  /// Creates a row for [gallery].
  const GalleryRow({required this.gallery, required this.onOpen, super.key});

  /// What to show.
  final GalleryDto gallery;

  /// Called when the person wants to see its photos.
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final strings = EventsAdminStrings.of(context);
    return eventsControl(
      'gallery_${gallery.id}',
      (key) => RealmTile(
        key: key,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        leading: PhotoThumbnail(photo: gallery.photos.firstOrNull),
        title: Text(gallery.title.resolve(strings.name)),
        subtitle: Text(
          [
            strings.photoCount(gallery.photos.length),
            if (!gallery.isPublished) strings.hidden,
          ].join(' · '),
        ),
        trailing: const Icon(RealmIcons.chevronRight),
        onPressed: onOpen,
      ),
    );
  }
}

/// The photos of one gallery, and what can be done with them.
///
/// Takes the place of the list and is no route, so that it goes away together
/// with the section when the person is no longer an admin.
class GalleryView extends StatelessWidget {
  /// Creates a view of [gallery], or says that it is gone if that is `null`.
  const GalleryView({
    required this.gallery,
    required this.picker,
    required this.onClose,
    super.key,
  });

  /// What to show.
  final GalleryDto? gallery;

  /// Finds photos on the device.
  final PhotoPicker picker;

  /// Goes back to the list.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final strings = EventsAdminStrings.of(context);
    final gallery = this.gallery;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Row(
          spacing: 8,
          children: [
            eventsControl(
              'back_button',
              (key) => RealmIconButton(
                key: key,
                tooltip: strings.back,
                icon: const Icon(RealmIcons.arrowLeft),
                onPressed: onClose,
              ),
            ),
            Expanded(
              child: Text(
                gallery?.title.resolve(strings.name) ?? strings.galleries,
                style: context.texts.heading,
              ),
            ),
            if (gallery != null) ...[
              eventsControl(
                'edit_gallery',
                (key) => RealmIconButton(
                  key: key,
                  tooltip: strings.edit,
                  icon: const Icon(RealmIcons.edit),
                  onPressed: () => editGallery(context, gallery: gallery),
                ),
              ),
              eventsControl(
                'delete_gallery',
                (key) => RealmIconButton(
                  key: key,
                  tooltip: strings.delete,
                  icon: const Icon(RealmIcons.delete),
                  onPressed: () => _deleteGallery(context, strings, gallery),
                ),
              ),
            ],
          ],
        ),
        Expanded(
          child: gallery == null
              ? Center(child: Text(strings.noGallery))
              : _photos(context, strings, gallery),
        ),
      ],
    );
  }

  Widget _photos(
    BuildContext context,
    EventsAdminStrings strings,
    GalleryDto gallery,
  ) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Wrap(
        spacing: 16,
        runSpacing: 8,
        crossAxisAlignment: .center,
        children: [
          eventsControl(
            'add_photos',
            (key) => RealmButton(
              key: key,
              icon: const Icon(RealmIcons.cameraPlus),
              onPressed: gallery.photos.length >= maxGalleryPhotos
                  ? null
                  : () => uploadPhotos(
                      context,
                      picker,
                      id: gallery.id,
                      isMultiple: true,
                      send: (events, request) =>
                          events.addGalleryPhoto(request),
                    ),
              child: Text(strings.addPhotos),
            ),
          ),
          Text(
            [
              '${gallery.photos.length} / $maxGalleryPhotos',
              if (!gallery.isPublished) strings.hidden,
            ].join(' · '),
          ),
        ],
      ),
      const SizedBox(height: 16),
      if (gallery.photos.isEmpty) Text(strings.noPhotos),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final (index, photo) in gallery.photos.indexed)
            Column(
              key: ValueKey('photo ${photo.id}'),
              children: [
                PhotoThumbnail(
                  photo: photo,
                  side: 132,
                  label: strings.photo(index + 1),
                ),
                eventsControl(
                  'delete_photo_${photo.id}',
                  (key) => RealmIconButton(
                    key: key,
                    tooltip: '${strings.delete}: ${strings.photo(index + 1)}',
                    icon: const Icon(RealmIcons.delete),
                    onPressed: () => deleteAfterAsking(
                      context,
                      name: strings.photo(index + 1),
                      text: strings.deletePhotoQuestion,
                      delete: (events) => events.deletePhoto(photo.id),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    ],
  );

  Future<void> _deleteGallery(
    BuildContext context,
    EventsAdminStrings strings,
    GalleryDto gallery,
  ) async {
    final isGone = await deleteAfterAsking(
      context,
      name: gallery.title.resolve(strings.name),
      text: strings.deleteGalleryQuestion,
      delete: (events) => events.deleteGallery(gallery.id),
    );
    if (isGone && context.mounted) {
      onClose();
    }
  }
}
