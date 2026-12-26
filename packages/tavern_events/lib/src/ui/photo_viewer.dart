import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/events_cubit.dart';
import 'events_strings.dart';

/// Shows [photos] one at a time over the whole screen, from [first] on.
///
/// Needs an [EventsCubit] above the navigator.
Future<void> showPhotos(
  BuildContext context, {
  required String title,
  required List<PhotoDto> photos,
  required int first,
  required String languageCode,
}) => showRealmPage(
  context: context,
  color: const Color(0xFF000000),
  builder: (_) => _PhotoViewer(
    title: title,
    photos: photos,
    first: first,
    strings: EventsStrings.fromCode(languageCode),
  ),
);

class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({
    required this.title,
    required this.photos,
    required this.first,
    required this.strings,
  });

  final String title;
  final List<PhotoDto> photos;
  final int first;
  final EventsStrings strings;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late int _index = widget.first;
  late final _pages = PageController(initialPage: _index);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _show(int index) {
    if (index >= 0 && index < widget.photos.length) {
      _pages.jumpToPage(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final count = widget.photos.length;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _show(_index - 1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _show(_index + 1),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.pop(context),
      },
      // Photos look best on black, whatever the colors of the venue.
      child: RealmTheme(
        style: RealmStyle.neutral(brightness: .dark),
        child: Builder(
          builder: (context) => Semantics(
            key: const ValueKey('tavern_events_viewer'),
            role: .dialog,
            explicitChildNodes: true,
            child: DefaultTextStyle(
              style: context.texts.body,
              child: IconTheme.merge(
                data: IconThemeData(color: context.colors.ink),
                child: Column(
                  children: [
                    Row(
                      children: [
                        _button(
                          'close_button',
                          strings.close,
                          RealmIcons.close,
                          () => Navigator.pop(context),
                          hasFocus: true,
                        ),
                        Expanded(
                          // What screen readers say when this opens.
                          child: Semantics(
                            namesRoute: true,
                            header: true,
                            container: true,
                            child: Text(
                              widget.title,
                              maxLines: 2,
                              overflow: .ellipsis,
                            ),
                          ),
                        ),
                        if (count > 1) ...[
                          Text('${_index + 1} / $count'),
                          _button(
                            'previous_button',
                            strings.previous,
                            RealmIcons.chevronLeft,
                            _index == 0 ? null : () => _show(_index - 1),
                          ),
                          _button(
                            'next_button',
                            strings.next,
                            RealmIcons.chevronRight,
                            _index == count - 1
                                ? null
                                : () => _show(_index + 1),
                          ),
                        ],
                      ],
                    ),
                    Expanded(
                      child: PageView.builder(
                        controller: _pages,
                        itemCount: count,
                        onPageChanged: (index) =>
                            setState(() => _index = index),
                        itemBuilder: (context, index) => Image.network(
                          '${context.read<EventsCubit>().photoUrl(widget.photos[index].id)}',
                          semanticLabel: strings.photo(
                            widget.title,
                            index + 1,
                            count,
                          ),
                          errorBuilder: (_, _, _) => const Center(
                            child: Icon(RealmIcons.imageBroken, size: 48),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _button(
    String id,
    String label,
    IconData icon,
    VoidCallback? onPressed, {
    bool hasFocus = false,
  }) => Semantics(
    identifier: 'tavern_events_$id',
    child: RealmIconButton(
      key: ValueKey('tavern_events_$id'),
      autofocus: hasFocus, // For the arrow keys.
      tooltip: label,
      icon: Icon(icon),
      onPressed: onPressed,
    ),
  );
}
