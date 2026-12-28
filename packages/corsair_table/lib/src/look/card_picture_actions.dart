import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../ui/card_tile.dart';
import 'card_pictures.dart';
import 'crop_dialog.dart';

/// Lets the player choose a picture of their own for [card], and go back to the
/// original. Shows nothing where the app keeps none.
class const CardPictureActions({required final CardDefinition card, super.key})
    extends StatefulWidget {
  @override
  State<CardPictureActions> createState() => _CardPictureActionsState();
}

class _CardPictureActionsState extends State<CardPictureActions> {
  bool _isBusy = false;
  String? _problem;

  String get _number => CardPictures.numberOf(widget.card);

  Future<void> _choose(CardPictures pictures) async {
    setState(() => _problem = null);
    final file = await pictures.files.pick();
    if (file == null || !mounted || _isBusy) return;
    final unreadable =
        '"${file.name}" is not a picture that can be shown here.';
    final bytes = file.bytes;
    if (bytes == null) return setState(() => _problem = unreadable);
    final crop = await showCropDialog(
      context,
      image: MemoryImage(bytes),
      shape: 1 / BoardCardTile.ratio,
      note: pictures.imageOf(_number) == null
          ? 'It is for ${widget.card.nameWithId}.'
          : 'It replaces and deletes the one that you have for '
                '${widget.card.nameWithId}.',
    );
    if (crop == null || !mounted) return;
    setState(() => _isBusy = true);
    try {
      final result = await pictures.add(_number, bytes, crop: crop);
      if (!mounted) return;
      setState(
        () => _problem = switch (result) {
          .added => null,
          .noRoom => 'This device has no room for the picture.',
          _ => unreadable,
        },
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pictures = CardPicturesScope.maybeOf(context);
    if (pictures == null) return const SizedBox.shrink();
    final hasOwn = pictures.imageOf(_number) != null;
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      spacing: 8,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Semantics(
              identifier: 'corsair_card_picture_choose',
              child: RealmButton.outline(
                key: const ValueKey('corsair_card_picture_choose'),
                onPressed: _isBusy ? null : () => unawaited(_choose(pictures)),
                icon: const Icon(RealmIcons.palette),
                child: Text(
                  hasOwn ? 'Change my picture' : 'Use my own picture',
                ),
              ),
            ),
            if (hasOwn)
              Semantics(
                identifier: 'corsair_card_picture_original',
                child: RealmButton.quiet(
                  key: const ValueKey('corsair_card_picture_original'),
                  onPressed: _isBusy
                      ? null
                      : () => unawaited(
                          askForOriginal(context, pictures, [_number]),
                        ),
                  child: const Text('Back to the original'),
                ),
              ),
          ],
        ),
        if (hasOwn)
          Semantics(
            identifier: 'corsair_card_picture_marked',
            child: RealmSwitchTile(
              key: const ValueKey('corsair_card_picture_marked'),
              padding: .zero,
              title: const Text(
                'Show name, numbers, and text on it at the table',
              ),
              value: pictures.isMarked(_number),
              onChanged: (value) {
                final isKept = pictures.mark(_number, isMarked: value);
                setState(
                  () => _problem = isKept
                      ? null
                      : 'This device has no room to keep that. It is only for '
                            'now.',
                );
              },
            ),
          ),
        if (_problem case final problem?)
          Semantics(
            liveRegion: true,
            child: Text(
              problem,
              key: const ValueKey('corsair_card_picture_problem'),
              style: context.texts.body.copyWith(color: context.colors.danger),
            ),
          ),
      ],
    );
  }
}

/// The cards with a picture of the player's own, and how to get more. Shows
/// nothing where the app keeps none.
class const OwnCardPicturesList({super.key}) extends StatelessWidget {
  static const _folderHint =
      ' You can also put pictures into the folder, with the number of the card '
      'as their name.';

  @override
  Widget build(BuildContext context) {
    final pictures = CardPicturesScope.maybeOf(context);
    if (pictures == null) return const SizedBox.shrink();
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final numbers = pictures.numbers;
    final openFolder = pictures.openFolder;
    return Column(
      crossAxisAlignment: .start,
      spacing: 12,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Semantics(
            header: true,
            child: Text('Pictures of cards', style: texts.title),
          ),
        ),
        Text(
          'Open a card in the catalog or at the table to give it a picture of '
          'your own. Only you see it.'
          '${openFolder == null ? '' : _folderHint}'
          '${numbers.isEmpty ? '' : ' Tap one here to get the original back.'}',
          style: texts.small.copyWith(color: colors.inkSoft),
        ),
        if (numbers.isNotEmpty)
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final number in numbers)
                MergeSemantics(
                  child: Semantics(
                    identifier: 'corsair_card_picture_$number',
                    label: pictures.labelOf(number),
                    child: RealmPressable(
                      key: ValueKey('corsair_card_picture_$number'),
                      onPressed: () => unawaited(
                        askForOriginal(context, pictures, [number]),
                      ),
                      corners: .circular(6),
                      child: ExcludeSemantics(
                        child: SizedBox(
                          width: 84,
                          child: Column(
                            spacing: 4,
                            children: [
                              ClipRRect(
                                borderRadius: .circular(6),
                                child: SizedBox(
                                  width: 63,
                                  height: 88,
                                  child: Image(
                                    image: pictures.imageOf(number)!,
                                    fit: .cover,
                                    alignment: .topCenter,
                                    errorBuilder: (_, _, _) =>
                                        const Icon(RealmIcons.imageBroken),
                                  ),
                                ),
                              ),
                              Text(
                                pictures.labelOf(number),
                                textAlign: .center,
                                maxLines: 3,
                                overflow: .ellipsis,
                                style: texts.small,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        if (openFolder != null)
          Semantics(
            identifier: 'corsair_card_picture_folder',
            child: RealmButton.outline(
              key: const ValueKey('corsair_card_picture_folder'),
              onPressed: () => unawaited(openFolder()),
              child: const Text('Open the folder'),
            ),
          ),
        if (numbers.length > 1)
          Semantics(
            identifier: 'corsair_card_picture_all',
            child: RealmButton.outline(
              key: const ValueKey('corsair_card_picture_all'),
              onPressed: () =>
                  unawaited(askForOriginal(context, pictures, numbers)),
              icon: const Icon(RealmIcons.delete),
              child: const Text('All originals back'),
            ),
          ),
      ],
    );
  }
}

/// Deletes the own pictures for the cards [numbers] if the player is sure.
Future<void> askForOriginal(
  BuildContext context,
  CardPictures pictures,
  List<String> numbers,
) async {
  final what = numbers.length == 1
      ? 'your picture for ${pictures.labelOf(numbers.single)}'
      : 'your ${numbers.length} pictures for cards';
  final isSure = await showRealmDialog<bool>(
    context: context,
    builder: (context) => RealmDialog(
      maxWidth: 400,
      title: const Text('Back to the original?'),
      content: Text(
        'This deletes $what'
        '${pictures.openFolder == null ? '' : ', also from the folder'}. '
        'The file that you chose in the app stays where it is.',
      ),
      actions: [
        for (final (name, label, build, answer) in const [
          ('keep', 'Keep it', RealmButton.quiet, false),
          ('delete', 'Delete', RealmButton.danger, true),
        ])
          Semantics(
            identifier: 'corsair_card_picture_$name',
            child: build(
              key: ValueKey('corsair_card_picture_$name'),
              onPressed: () => Navigator.pop(context, answer),
              child: Text(label),
            ),
          ),
      ],
    ),
  );
  if (isSure ?? false) {
    for (final number in numbers) {
      await pictures.remove(number);
    }
  }
}
