import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'player_look.dart';
import 'player_looks.dart';

/// Lets the player choose the colors of the whole app.
class const AppLookOptions({required final PlayerLooks looks, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: looks,
    builder: (context, _) {
      final look = looks.look;
      return Column(
        crossAxisAlignment: .stretch,
        spacing: 8,
        children: [
          const Text('Light or dark'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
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
                    selected: look.brightness == brightness,
                    onSelected: (_) => looks.look = look.copyWith(
                      brightness: () => brightness,
                    ),
                    child: Text(label),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          const Text('Colors of the app'),
          Wrap(
            spacing: 6,
            runSpacing: 10,
            children: [
              _Palette(
                id: 'corsair_look_app_color_default',
                label: 'Standard color',
                text: 'Standard',
                color: StandardColor.of(context),
                isChosen: look.appColor == null,
                onPressed: () =>
                    looks.look = look.copyWith(appColor: () => null),
              ),
              for (final color in LookColor.values)
                _Palette(
                  id: 'corsair_look_app_color_${color.name}',
                  label: color.label,
                  text: color.label,
                  color: color.vivid,
                  isChosen: look.appColor == color,
                  onPressed: () =>
                      looks.look = look.copyWith(appColor: () => color),
                ),
            ],
          ),
        ],
      );
    },
  );
}

/// The color of the operator, which the app has until the player chooses one.
class const StandardColor({
  required final Color color,
  required super.child,
  super.key,
}) extends InheritedWidget {
  /// The color around [context]. Without one, the color that the app has now.
  static Color of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StandardColor>()?.color ??
      context.colors.splash;

  @override
  bool updateShouldNotify(StandardColor oldWidget) => color != oldWidget.color;
}

/// The colors of the whole app, as a small page.
class const _Palette({
  required final String id,
  required final String label,
  required final String text,
  required final Color color,
  required final bool isChosen,
  required final VoidCallback onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    // As the app would look with it.
    final page = RealmColors.of(color, style.brightness, finish: style.finish);
    // The name belongs to the control.
    return MergeSemantics(
      child: Semantics(
        identifier: id,
        label: label,
        child: RealmPressable(
          key: ValueKey(id),
          onPressed: onPressed,
          selected: isChosen,
          part: .small,
          child: Padding(
            padding: const .all(4),
            child: ExcludeSemantics(
              child: Column(
                spacing: 4,
                children: [
                  DecoratedBox(
                    decoration: style.plate(
                      .small,
                      color: page.ground,
                      line: isChosen
                          ? style.colors.ink
                          : style.colors.lineStrong,
                      width: isChosen ? 3 : 1,
                    ),
                    child: SizedBox(
                      width: 76,
                      height: 44,
                      child: CustomPaint(
                        painter: _PalettePainter(page),
                        child: isChosen
                            ? Align(
                                alignment: const Alignment(0.6, 0.5),
                                child: Icon(
                                  RealmIcons.check,
                                  size: 20,
                                  color: page.onSplash,
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
                  Text(
                    text,
                    style: style.texts.small.copyWith(
                      color: style.colors.ink,
                      fontWeight: .w700,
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

/// A shard of the color on its page, and a line of text.
class const _PalettePainter(final RealmColors page) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).deflate(5);
    canvas
      ..drawPath(
        Path()
          ..moveTo(box.left + box.width * 0.62, box.top)
          ..lineTo(box.right, box.top)
          ..lineTo(box.right - 1, box.bottom)
          ..lineTo(box.left + box.width * 0.36, box.bottom)
          ..close(),
        Paint()..color = page.splash,
      )
      ..drawRect(
        .fromLTWH(box.left + 3, box.top + 6, box.width * 0.36, 4),
        Paint()..color = page.ink,
      )
      ..drawRect(
        .fromLTWH(box.left + 3, box.top + 14, box.width * 0.24, 4),
        Paint()..color = page.brand,
      );
  }

  @override
  bool shouldRepaint(_PalettePainter oldDelegate) => page != oldDelegate.page;
}

/// Every [LookColor] to choose from.
class const LookColors({
  /// Part of what tests find the colors by.
  required final String name,
  required final LookColor chosen,
  required final ValueChanged<LookColor> onChosen,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Wrap(
    children: [
      for (final color in LookColor.values)
        _Swatch(
          id: 'corsair_look_${name}_color_${color.name}',
          label: color.label,
          color: color.base,
          isChosen: chosen == color,
          onPressed: () => onChosen(color),
        ),
    ],
  );
}

/// Every [ArrowColor] to choose from.
class const ArrowColors({
  /// Part of what tests find the colors by.
  required final String name,

  /// What the color is for.
  required final String label,
  required final ArrowColor chosen,
  required final ValueChanged<ArrowColor> onChosen,

  /// Whether what gets the color has some of its own.
  final bool hasOwn = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: .center,
    children: [
      if (hasOwn)
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: _marked(
            'corsair_look_${name}_color_own',
            (key) => RealmChip(
              key: key,
              selected: chosen == .own,
              onSelected: (_) => onChosen(.own),
              child: Text(ArrowColor.own.label),
            ),
          ),
        ),
      for (final color in ArrowColor.forAll)
        _Swatch(
          id: 'corsair_look_${name}_color_${color.name}',
          label: '$label: ${color.label}',
          color: color.body,
          isChosen: chosen == color,
          onPressed: () => onChosen(color),
        ),
    ],
  );
}

/// A control that tests find by [id], in Flutter and in a browser.
Widget _marked(String id, Widget Function(Key key) build) =>
    Semantics(identifier: id, child: build(ValueKey(id)));

/// One color to choose.
class const _Swatch({
  required final String id,
  required final String label,
  required final Color color,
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
                    color: color,
                    border: Border.all(
                      color: isChosen ? colors.ink : colors.lineStrong,
                      width: isChosen ? 3 : 1,
                    ),
                  ),
                  child: isChosen
                      ? Icon(
                          RealmIcons.check,
                          size: 18,
                          color: color.computeLuminance() > 0.3
                              ? const Color(0xFF14060A)
                              : const Color(0xFFFFFFFF),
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
