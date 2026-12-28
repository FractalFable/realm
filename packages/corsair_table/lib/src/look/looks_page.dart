import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'design_paint.dart';
import 'player_look.dart';
import 'player_looks.dart';

/// Lets the player choose how the table looks.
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

  PlayerLooks get _looks => widget.looks;
  PlayerLook get _look => _looks.look;

  void _choose(LookKind kind, LookDesign? design) =>
      _looks.look = _look.withSide(
        _look.side(isMine: _isMine).change(kind, design),
        isMine: _isMine,
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _looks,
    builder: (context, _) => RealmPage(
      key: const ValueKey('corsair_looks_page'),
      topBar: const RealmTopBar(
        backKey: ValueKey('corsair_looks_back'),
        title: Text('Playmats and sleeves'),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: _options(context),
          ),
        ),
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
                  onSelected: (_) => setState(() => _isMine = isMine),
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
        ],
      ),
      if (design case DrawnDesign(:final pattern, :final color))
        _colors(
          kind.name,
          chosen: color,
          onChosen: (color) => _choose(kind, DrawnDesign(pattern, color)),
        ),
    ];
  }

  Widget _colors(
    String name, {
    required LookColor chosen,
    required ValueChanged<LookColor> onChosen,
  }) => Wrap(
    children: [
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

/// One color to choose.
class const _Swatch({
  required final String id,
  required final String label,
  required final LookColor color,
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
                    color: color.base,
                    border: Border.all(
                      color: isChosen ? colors.ink : colors.lineStrong,
                      width: isChosen ? 3 : 1,
                    ),
                  ),
                  child: isChosen
                      ? const Icon(
                          RealmIcons.check,
                          size: 18,
                          color: Color(0xFFFFFFFF),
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
