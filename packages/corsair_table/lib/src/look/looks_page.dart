import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../ui/card_tile.dart';
import 'design_paint.dart';
import 'picture_files.dart';
import 'player_look.dart';
import 'player_looks.dart';

/// Lets the player choose how the table and the app look.
Future<void> showLooksPage(BuildContext context, PlayerLooks looks) =>
    showRealmPage(
      context: context,
      canDismiss: true, // Everything is kept at once.
      builder: (_) => _LooksPage(looks: looks),
    );

class const _LooksPage({required final PlayerLooks looks})
    extends StatefulWidget {
  @override
  State<_LooksPage> createState() => _LooksPageState();
}

class _LooksPageState extends State<_LooksPage> {
  bool _isMine = true;

  /// What is being added now, or what went wrong with it.
  LookKind? _adding;
  ({LookKind kind, String text})? _problem;

  PlayerLooks get _looks => widget.looks;
  PlayerLook get _look => _looks.look;

  void _choose(LookKind kind, LookDesign? design) {
    setState(() => _problem = null);
    _looks.look = _look.withSide(
      _look.side(isMine: _isMine).change(kind, design),
      isMine: _isMine,
    );
  }

  Future<void> _add(LookKind kind) async {
    if (_adding != null) return;
    void tell(String text) =>
        setState(() => _problem = (kind: kind, text: text));
    if (_looks.picturesFor(kind).length >= kind.maxPictures) {
      return tell(_tooMany(kind));
    }
    final isMine = _isMine;
    setState(() => _problem = null);
    final files = _looks.files;
    final file = files.canPick
        ? await files.pick()
        : await showRealmDialog<PictureFile>(
            context: context,
            builder: (_) => _FoundPictures(files: files),
          );
    // Only one at a time. This asks after the choice, because an old browser
    // does not tell that none was chosen, and the player can then ask again.
    if (file == null || !mounted || _adding != null) return;
    setState(() => _adding = kind);
    try {
      final (:result, :id) = switch (file.bytes) {
        final bytes? => await _looks.add(bytes, kind),
        null => (result: AddedPicture.unreadable, id: ''),
      };
      if (result == .added) {
        _looks.look = _look.withSide(
          _look.side(isMine: isMine).change(kind, OwnPicture(id)),
          isMine: isMine,
        );
      } else if (mounted) {
        tell(switch (result) {
          .tooMany => _tooMany(kind),
          .noRoom =>
            'This device has no room for the picture. Delete another one '
                'first.',
          _ => '"${file.name}" is not a picture that can be shown here.',
        });
      }
    } finally {
      if (mounted) setState(() => _adding = null);
    }
  }

  static String _tooMany(LookKind kind) =>
      'You can keep ${kind.maxPictures} pictures here. Choose one of them and '
      'delete it first.';

  Future<void> _delete(String id) async {
    final isSure = await showRealmDialog<bool>(
      context: context,
      builder: (context) => RealmDialog(
        maxWidth: 400,
        title: const Text('Delete this picture?'),
        content: const Text('It is deleted only here in the app.'),
        actions: [
          _marked(
            'corsair_look_keep_picture',
            (key) => RealmButton.quiet(
              key: key,
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep it'),
            ),
          ),
          _marked(
            'corsair_look_delete_picture_yes',
            (key) => RealmButton.danger(
              key: key,
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ),
        ],
      ),
    );
    if (isSure ?? false) {
      if (mounted) setState(() => _problem = null);
      _looks.remove(id);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _looks,
    builder: (context, _) => RealmPage(
      key: const ValueKey('corsair_looks_page'),
      topBar: const RealmTopBar(
        backKey: ValueKey('corsair_looks_back'),
        title: Text('Playmats, sleeves, and colors'),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final options = _options(context);
          if (box.maxWidth >= 900) {
            return Row(
              crossAxisAlignment: .stretch,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(child: _Preview(look: _look)),
                  ),
                ),
                SizedBox(
                  width: math.max(440, box.maxWidth * 0.36),
                  child: ColoredBox(
                    color: context.colors.surface,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: options,
                    ),
                  ),
                ),
              ],
            );
          }
          final preview = Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: _Preview(look: _look),
              ),
            ),
          );
          // On a phone on its side, the preview would leave no room.
          final isHigh = box.maxHeight >= 560;
          return Column(
            crossAxisAlignment: .stretch,
            children: [
              if (isHigh) preview,
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: .stretch,
                    children: [
                      if (!isHigh) preview,
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: options,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _options(BuildContext context) {
    final soft = context.texts.small.copyWith(color: context.colors.inkSoft);
    final hasMat = _look.mine.mat != null || _look.theirs.mat != null;
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final isMine in const [true, false])
              _marked(
                isMine ? 'corsair_look_mine' : 'corsair_look_theirs',
                (key) => RealmChip(
                  key: key,
                  selected: _isMine == isMine,
                  onSelected: (_) => setState(() {
                    _isMine = isMine;
                    _problem = null;
                  }),
                  child: Text(isMine ? 'My side' : "Opponent's side"),
                ),
              ),
          ],
        ),
        Text(
          'This is how the table looks for you. Opponents online do not see it.',
          style: soft,
        ),
        _heading(context, 'Playmat'),
        if (!_isMine && _look.isOneMat)
          const Text('Your own playmat covers the whole table.')
        else
          ..._designs(context, .mat),
        _switch(
          'corsair_look_one_mat',
          'My playmat covers the whole table',
          value: _look.isOneMat,
          onChanged: (value) => _looks.look = _look.copyWith(isOneMat: value),
        ),
        if (hasMat) ...[
          const Text('How clearly playmats show'),
          _slider(
            'corsair_look_strength',
            'How clearly playmats show',
            value: _look.matStrength,
            max: PlayerLook.maxStrength,
            onChanged: (value) =>
                _looks.look = _look.copyWith(matStrength: value),
          ),
        ],
        _switch(
          'corsair_look_places',
          'Mark empty places for cards',
          value: _look.showsPlaces,
          onChanged: (value) =>
              _looks.look = _look.copyWith(showsPlaces: value),
        ),
        _heading(context, 'Sleeves'),
        ..._designs(context, .sleeve),
        _heading(context, 'Color of buttons and links'),
        _colors(
          'app',
          chosen: _look.appColor,
          hasDefault: true,
          onChosen: (color) =>
              _looks.look = _look.copyWith(appColor: () => color),
        ),
        _heading(context, 'Light or dark'),
        Wrap(
          spacing: 8,
          children: [
            for (final (name, label, brightness) in const [
              ('device', 'Like my device', null),
              ('light', 'Light', Brightness.light),
              ('dark', 'Dark', Brightness.dark),
            ])
              _marked(
                'corsair_look_$name',
                (key) => RealmChip(
                  key: key,
                  selected: _look.brightness == brightness,
                  onSelected: (_) => _looks.look = _look.copyWith(
                    brightness: () => brightness,
                  ),
                  child: Text(label),
                ),
              ),
          ],
        ),
      ],
    );
  }

  static Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Semantics(
      header: true,
      child: Text(text, style: context.texts.title),
    ),
  );

  static Widget _switch(
    String id,
    String label, {
    required bool value,
    required ValueChanged<bool> onChanged,
  }) => _marked(
    id,
    (key) => RealmSwitchTile(
      key: key,
      padding: .zero,
      title: Text(label),
      value: value,
      onChanged: onChanged,
    ),
  );

  static Widget _slider(
    String id,
    String label, {
    required int value,
    required int max,
    required ValueChanged<int> onChanged,
  }) => _marked(
    id,
    (key) => RealmSlider(
      key: key,
      label: label,
      value: value,
      max: max,
      onChanged: onChanged,
    ),
  );

  List<Widget> _designs(BuildContext context, LookKind kind) {
    final design = _look.side(isMine: _isMine)[kind];
    final color = design is DrawnDesign ? design.color : LookColor.ocean;
    final what = kind == .mat ? 'Playmat' : 'Sleeves';
    final size = kind == .mat ? const Size(108, 62) : const Size(56, 78);
    Widget tile(
      String id,
      String label, {
      required Widget child,
      required VoidCallback? onPressed,
      bool? isChosen,
    }) => _Tile(
      id: 'corsair_look_${kind.name}_$id',
      label: '$what: $label',
      text: label,
      size: size,
      isChosen: isChosen,
      onPressed: onPressed,
      child: child,
    );
    return [
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          tile(
            'default',
            'Standard',
            isChosen: design == null,
            onPressed: () => _choose(kind, null),
            child: kind == .mat
                ? ColoredBox(color: context.colors.sunken)
                : ColoredBox(
                    color: context.colors.leafSoft,
                    child: Icon(
                      RealmIcons.sailboat,
                      size: 20,
                      color: context.colors.leaf,
                    ),
                  ),
          ),
          for (final pattern in LookPattern.values)
            tile(
              pattern.name,
              pattern.label,
              isChosen: design is DrawnDesign && design.pattern == pattern,
              onPressed: () => _choose(kind, DrawnDesign(pattern, color)),
              child: DesignPaint(
                design: DrawnDesign(pattern, color),
                kind: kind,
              ),
            ),
          for (final (index, picture) in _looks.picturesFor(kind).indexed)
            tile(
              'picture_$index',
              'Picture ${index + 1}',
              isChosen: design is OwnPicture && design.id == picture.id,
              onPressed: () => _choose(
                kind,
                design is OwnPicture && design.id == picture.id
                    ? design
                    : OwnPicture(picture.id),
              ),
              child: DesignPaint(
                design: OwnPicture(picture.id),
                kind: kind,
                fallback: const Icon(RealmIcons.imageBroken),
              ),
            ),
          tile(
            'add',
            _adding == kind ? 'Adding…' : 'My picture',
            onPressed: _adding == null ? () => unawaited(_add(kind)) : null,
            child: ColoredBox(
              color: context.colors.raised,
              child: Icon(RealmIcons.add, color: context.colors.brand),
            ),
          ),
        ],
      ),
      if (_problem case (kind: final failed, :final text) when failed == kind)
        Semantics(
          liveRegion: true,
          child: Text(
            text,
            key: ValueKey('corsair_look_${kind.name}_problem'),
            style: context.texts.body.copyWith(color: context.colors.danger),
          ),
        ),
      if (design case DrawnDesign(:final pattern, :final color))
        _colors(
          kind.name,
          chosen: color,
          onChosen: (color) => _choose(kind, DrawnDesign(pattern, color!)),
        ),
      if (design case OwnPicture(:final id, :final part)) ...[
        const Text('Which part of the picture shows'),
        _slider(
          'corsair_look_${kind.name}_part',
          'Which part of the picture shows',
          value: part,
          max: OwnPicture.maxPart,
          onChanged: (part) => _choose(kind, OwnPicture(id, part: part)),
        ),
        Align(
          alignment: .centerLeft,
          child: _marked(
            'corsair_look_${kind.name}_delete',
            (key) => RealmButton.outline(
              key: key,
              onPressed: () => unawaited(_delete(id)),
              icon: const Icon(RealmIcons.delete),
              child: const Text('Delete this picture'),
            ),
          ),
        ),
      ],
    ];
  }

  Widget _colors(
    String name, {
    required LookColor? chosen,
    required ValueChanged<LookColor?> onChosen,
    bool hasDefault = false,
  }) => Wrap(
    children: [
      if (hasDefault)
        _Swatch(
          id: 'corsair_look_${name}_color_default',
          label: 'Standard color',
          color: null,
          isChosen: chosen == null,
          onPressed: () => onChosen(null),
        ),
      for (final color in LookColor.values)
        _Swatch(
          id: 'corsair_look_${name}_color_${color.name}',
          label: color.label,
          color: color,
          isChosen: chosen == color,
          onPressed: () => onChosen(color),
        ),
    ],
  );
}

/// A control that tests find by [id], in Flutter and in a browser.
Widget _marked(String id, Widget Function(Key key) build) =>
    Semantics(identifier: id, child: build(ValueKey(id)));

/// A small picture to choose, with its name below it.
class const _Tile({
  required final String id,
  required final String label,
  required final String text,
  required final Size size,
  required final bool? isChosen,
  required final VoidCallback? onPressed,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isChosen = this.isChosen ?? false;
    final corners = BorderRadius.circular(8);
    // The name belongs to the control.
    return MergeSemantics(
      child: Semantics(
        identifier: id,
        label: label,
        child: RealmPressable(
          key: ValueKey(id),
          onPressed: onPressed,
          selected: this.isChosen,
          corners: corners,
          child: ExcludeSemantics(
            child: SizedBox(
              width: math.max(size.width, 72),
              child: Column(
                spacing: 4,
                children: [
                  Container(
                    width: size.width,
                    height: size.height,
                    clipBehavior: .antiAlias,
                    decoration: BoxDecoration(borderRadius: corners),
                    foregroundDecoration: BoxDecoration(
                      borderRadius: corners,
                      border: Border.all(
                        color: isChosen ? colors.brand : colors.lineStrong,
                        width: isChosen ? 3 : 1,
                      ),
                    ),
                    child: child,
                  ),
                  Text(
                    text,
                    textAlign: .center,
                    maxLines: 2,
                    overflow: .ellipsis,
                    style: context.texts.small.copyWith(
                      color: isChosen ? colors.brand : colors.ink,
                      fontWeight: isChosen ? .w700 : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One color to choose. Without a [color], it is that of the operator.
class const _Swatch({
  required final String id,
  required final String label,
  required final LookColor? color,
  required final bool isChosen,
  required final VoidCallback onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // The name belongs to the control.
    return MergeSemantics(
      child: Semantics(
        identifier: id,
        label: label,
        child: RealmTooltip(
          message: label,
          child: RealmPressable(
            key: ValueKey(id),
            onPressed: onPressed,
            selected: isChosen,
            corners: BorderRadius.circular(24),
            child: SizedBox.square(
              dimension: 48,
              child: Center(
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: .circle,
                    color: color?.base ?? colors.sunken,
                    border: Border.all(
                      color: isChosen ? colors.ink : colors.lineStrong,
                      width: isChosen ? 3 : 1,
                    ),
                  ),
                  child: isChosen
                      ? Icon(
                          RealmIcons.check,
                          size: 18,
                          color: color == null
                              ? colors.ink
                              : const Color(0xFFFFFFFF),
                        )
                      : color == null
                      ? Icon(
                          RealmIcons.prohibit,
                          size: 18,
                          color: colors.inkSoft,
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small table with a few cards on it.
class const _Preview({required final PlayerLook look}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      label: 'Preview of the table',
      image: true,
      child: ExcludeSemantics(
        child: AspectRatio(
          aspectRatio: 2.24, // As a table on a wide screen.
          child: Container(
            clipBehavior: .antiAlias,
            decoration: BoxDecoration(
              color: colors.sunken,
              borderRadius: BorderRadius.circular(10),
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: colors.lineStrong),
            ),
            child: OnMat(
              design: look.isOneMat ? look.mine.mat : null,
              child: LayoutBuilder(
                builder: (context, box) => Column(
                  children: [
                    for (final isMine in const [false, true])
                      Expanded(
                        child: _half(context, box.maxHeight / 2, isMine),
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

  Widget _half(BuildContext context, double height, bool isMine) {
    final colors = context.colors;
    final own = look.side(isMine: isMine).mat;
    final hasMat = (look.isOneMat ? look.mine.mat : own) != null;
    final cardHeight = height * 0.74;
    final width = cardHeight / BoardCardTile.ratio;
    Widget back(double width) => CardBackTile(
      isMine: isMine,
      width: width,
      height: BoardCardTile.heightFor(width),
    );
    Widget card(IconData? icon) => Container(
      width: width,
      height: cardHeight,
      decoration: BoxDecoration(
        color: icon != null
            ? colors.raised
            : look.showsPlaces
            ? hasMat
                  ? colors.ground.withValues(alpha: 0.4)
                  : colors.line.withValues(alpha: 0.28)
            : null,
        borderRadius: BorderRadius.circular(width * 0.06),
        border: icon == null ? null : Border.all(color: colors.lineStrong),
      ),
      child: icon == null
          ? null
          : Icon(icon, size: width * 0.5, color: colors.inkSoft),
    );
    return OnMat(
      design: look.isOneMat ? null : own,
      child: ColoredBox(
        color: hasMat
            ? colors.ground.withValues(alpha: look.veil)
            : colors.sunken,
        child: Row(
          mainAxisAlignment: .spaceEvenly,
          children: [
            back(width * 0.8),
            card(RealmIcons.shieldStar),
            card(RealmIcons.sword),
            card(RealmIcons.sword),
            card(null),
            card(null),
            back(width * 0.8),
          ],
        ),
      ),
    );
  }
}

/// The newest pictures in the downloads, where the app cannot open a window for
/// files.
class const _FoundPictures({required final PictureFiles files})
    extends StatefulWidget {
  @override
  State<_FoundPictures> createState() => _FoundPicturesState();
}

class _FoundPicturesState extends State<_FoundPictures> {
  late final Future<List<PictureFile>> _found = widget.files.find();

  @override
  Widget build(BuildContext context) => RealmDialog(
    key: const ValueKey('corsair_look_found'),
    fillsWidth: true,
    title: const Text('Choose a picture'),
    content: FutureBuilder(
      future: _found,
      builder: (context, found) => switch (found.hasError
          ? const <PictureFile>[]
          : found.data) {
        null => const Center(
          child: RealmSpinner(semanticsLabel: 'Looking for pictures'),
        ),
        final files => Column(
          crossAxisAlignment: .stretch,
          spacing: 16,
          children: [
            Text(
              files.isEmpty
                  ? 'There is no picture in your Downloads folder. Put one '
                        'there, and open this again.'
                  : 'These are the newest pictures in your Downloads folder.',
            ),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final (index, file) in files.indexed)
                  _Tile(
                    id: 'corsair_look_found_$index',
                    label: file.name,
                    text: file.name,
                    size: const Size(116, 78),
                    isChosen: null,
                    onPressed: () => Navigator.pop(context, file),
                    child: _picture(file.bytes),
                  ),
              ],
            ),
          ],
        ),
      },
    ),
    actions: [
      _marked(
        'corsair_look_found_close',
        (key) => RealmButton.quiet(
          key: key,
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ),
    ],
  );

  static Widget _picture(Uint8List? bytes) => bytes == null
      ? const Icon(RealmIcons.imageBroken)
      : Image.memory(
          bytes,
          fit: .cover,
          cacheWidth: 240,
          errorBuilder: (_, _, _) => const Icon(RealmIcons.imageBroken),
        );
}
