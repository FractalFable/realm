import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/events_admin_cubit.dart';
import '../photos/photo_picker.dart';
import '../repositories/event_admin_repository.dart';
import 'events_admin_controls.dart';
import 'events_admin_strings.dart';

/// Lets the person choose photos, and adds them to the event or gallery called
/// [id] with [send].
///
/// Needs an [EventsAdminCubit] above [context].
Future<void> uploadPhotos(
  BuildContext context,
  PhotoPicker picker, {
  required String id,
  required bool isMultiple,
  required Future<ApiResult<void>> Function(
    EventAdminRepository repository,
    AddPhotoRequest request,
  )
  send,
}) async {
  final cubit = context.read<EventsAdminCubit>();
  // The list may drop the row of [context] while the person is choosing.
  final navigator = Navigator.of(context, rootNavigator: true);
  final files = await picker.pick(isMultiple: isMultiple);
  if (files.isEmpty || cubit.isClosed || !navigator.mounted) {
    return;
  }
  await showDialog<void>(
    context: navigator.context,
    barrierDismissible: false,
    builder: (_) => _UploadDialog(
      count: files.length,
      run: (onProgress) =>
          cubit.addPhotos(id, files, send: send, onProgress: onProgress),
    ),
  );
}

/// Shows how far it is. Closes by itself if everything worked, and otherwise
/// says what did not.
class _UploadDialog extends StatefulWidget {
  const _UploadDialog({required this.count, required this.run});

  final int count;
  final Future<PhotoUpload> Function(void Function(int done) onProgress) run;

  @override
  State<_UploadDialog> createState() => _UploadDialogState();
}

class _UploadDialogState extends State<_UploadDialog> {
  int _done = 0;
  PhotoUpload? _outcome;

  @override
  void initState() {
    super.initState();
    // Errors come back as a value.
    // ignore: discarded_futures
    _run();
  }

  Future<void> _run() async {
    final outcome = await widget.run((done) {
      if (mounted) {
        setState(() => _done = done);
      }
    });
    if (!mounted) {
      return;
    }
    final error = outcome.error;
    final hasNews = outcome.unreadable > 0 || error != null;
    // If something covers this dialog, closing would close that instead.
    if ((!hasNews || isRefusal(error)) &&
        (ModalRoute.of(context)?.isCurrent ?? false)) {
      return Navigator.pop(context);
    }
    setState(() => _outcome = outcome);
  }

  @override
  Widget build(BuildContext context) {
    final strings = EventsAdminStrings.of(context);
    final outcome = _outcome;
    return PopScope(
      canPop: outcome != null,
      child: AlertDialog(
        key: const ValueKey('tavern_events_admin_upload_dialog'),
        scrollable: true,
        title: Text(strings.addingPhotos),
        content: Semantics(
          liveRegion: true,
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 16,
            children: outcome == null
                ? [
                    LinearProgressIndicator(
                      value: _done / widget.count,
                      semanticsLabel: strings.addingPhotos,
                    ),
                    Text(strings.progress(_done, widget.count)),
                  ]
                : [
                    if (outcome.unreadable > 0)
                      Text(strings.unreadable(outcome.unreadable)),
                    if (outcome.error case final error?)
                      Text(strings.explain(error)),
                    Text(strings.added(outcome.added, widget.count)),
                  ],
          ),
        ),
        actions: [
          if (outcome != null)
            eventsControl(
              'close_button',
              (key) => TextButton(
                key: key,
                onPressed: () => Navigator.pop(context),
                child: Text(strings.close),
              ),
            ),
        ],
      ),
    );
  }
}

/// A small version of [photo], cut to a square.
class PhotoThumbnail extends StatelessWidget {
  /// Creates a thumbnail, or a sign that there is no photo.
  const PhotoThumbnail({
    required this.photo,
    super.key,
    this.side = 56,
    this.label,
  });

  /// What to show.
  final PhotoDto? photo;

  /// Its width and height.
  final double side;

  /// What a screen reader says, or `null` if other text is next to it.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(
        child: Icon(Icons.image_outlined, color: colors.onSurfaceVariant),
      ),
    );
    return SizedBox.square(
      dimension: side,
      child: ClipRRect(
        borderRadius: .circular(8),
        child: photo == null
            ? placeholder
            : Image.network(
                '${context.read<EventsAdminCubit>().smallPhotoUrl(photo!.id)}',
                fit: .cover,
                semanticLabel: label,
                excludeFromSemantics: label == null,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}
