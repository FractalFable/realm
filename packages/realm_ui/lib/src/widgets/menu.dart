import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../icons/realm_icons.dart';
import '../labels.dart';
import '../theme/plates.dart';
import '../theme/realm_theme.dart';
import 'button.dart';
import 'pressable.dart';

/// One thing to pick from a [RealmMenuButton] or a `RealmSelect`.
@immutable
class RealmOption<T> {
  /// Creates a choice.
  const RealmOption({
    required this.value,
    required this.child,
    this.key,
    this.identifier,
    this.icon,
    this.isEnabled = true,
    this.locale,
  });

  /// What this stands for.
  final T value;

  /// Mostly a [Text].
  final Widget child;

  /// The key of the control.
  final Key? key;

  /// How tests in a browser find the control.
  final String? identifier;

  /// In front of [child].
  final Widget? icon;

  /// Whether people can pick this now.
  final bool isEnabled;

  /// The language of [child], if it is not that of the app.
  final Locale? locale;
}

/// Opens [options] next to the widget of [context], and returns the one that
/// people pick, or `null` if they pick none.
///
/// [selected] gets a check mark and the focus, also where it is `null` and that
/// is one of the [options]. With [fillsWidth], the menu is
/// at least as wide as the widget.
Future<RealmOption<T>?> showRealmMenu<T>({
  required BuildContext context,
  required List<RealmOption<T>> options,
  T? selected,
  bool fillsWidth = false,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final box = context.findRenderObject()! as RenderBox;
  final page = navigator.overlay!.context.findRenderObject()! as RenderBox;
  final anchor = box.localToGlobal(Offset.zero, ancestor: page) & box.size;
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  return navigator.push(
    RawDialogRoute<RealmOption<T>>(
      barrierLabel: RealmLabels.of(context).dismiss,
      barrierColor: const Color(0x00000000),
      transitionDuration: const Duration(milliseconds: 120),
      traversalEdgeBehavior: .closedLoop,
      pageBuilder: (context, _, _) => themes.wrap(
        SafeArea(
          child: CustomSingleChildLayout(
            delegate: _MenuPlace(
              anchor.shift(-MediaQuery.paddingOf(context).topLeft),
              minWidth: fillsWidth ? anchor.width : 0,
            ),
            // In a browser the arrows only scroll, unless told otherwise.
            child: Shortcuts(
              shortcuts: const {
                SingleActivator(LogicalKeyboardKey.arrowUp):
                    DirectionalFocusIntent(.up),
                SingleActivator(LogicalKeyboardKey.arrowDown):
                    DirectionalFocusIntent(.down),
              },
              child: _Menu(options: options, selected: selected),
            ),
          ),
        ),
      ),
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

/// Below the control if there is room, else above it, and never off the screen.
class _MenuPlace extends SingleChildLayoutDelegate {
  const _MenuPlace(this.anchor, {required this.minWidth});

  final Rect anchor;
  final double minWidth;

  static const _edge = 8.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.max<double>(0, constraints.maxWidth - 2 * _edge);
    return BoxConstraints(
      minWidth: math.min(math.max(minWidth, 160), width),
      maxWidth: math.min(math.max(minWidth, 360), width),
      maxHeight: math.max(0, constraints.maxHeight - 2 * _edge),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final right = math.max(_edge, size.width - child.width - _edge);
    final bottom = math.max(_edge, size.height - child.height - _edge);
    final below = anchor.bottom + 4;
    final above = anchor.top - child.height - 4;
    // Lined up with the side of the control that is nearer to the edge.
    final left = anchor.center.dx > size.width / 2
        ? anchor.right - child.width
        : anchor.left;
    return Offset(
      left.clamp(_edge, right),
      (below <= bottom || above < _edge ? below : above).clamp(_edge, bottom),
    );
  }

  @override
  bool shouldRelayout(_MenuPlace old) =>
      old.anchor != anchor || old.minWidth != minWidth;
}

class _Menu<T> extends StatelessWidget {
  const _Menu({required this.options, required this.selected});

  final List<RealmOption<T>> options;
  final T? selected;

  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final colors = style.colors;
    final chosen = options.indexWhere((option) => option.value == selected);
    final first = chosen >= 0
        ? chosen
        : options.indexWhere((option) => option.isEnabled);
    return Semantics(
      role: SemanticsRole.menu,
      scopesRoute: true,
      explicitChildNodes: true,
      child: DecoratedBox(
        decoration: style.plate(
          .control,
          color: colors.raised,
          line: style.isInk ? null : colors.lineStrong,
          under: colors.splash,
        ),
        child: PlateClip(
          shape: style.shapeOf(.control),
          child: IntrinsicWidth(
            child: SingleChildScrollView(
              padding: const .symmetric(vertical: 6),
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: .stretch,
                children: [
                  for (final (index, option) in options.indexed)
                    _MenuRow(
                      option: option,
                      isSelected: index == chosen,
                      hasMarks: chosen >= 0,
                      autofocus: index == first,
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

class _MenuRow extends StatefulWidget {
  const _MenuRow({
    required this.option,
    required this.isSelected,
    required this.hasMarks,
    required this.autofocus,
  });

  final RealmOption<Object?> option;
  final bool isSelected;

  /// Whether any row has a check mark.
  final bool hasMarks;
  final bool autofocus;

  @override
  State<_MenuRow> createState() => _MenuRowState();
}

class _MenuRowState extends State<_MenuRow> {
  @override
  void initState() {
    super.initState();
    if (widget.isSelected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Scrollable.ensureVisible(context, alignment: 0.5).ignore();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final option = widget.option;
    final colors = context.colors;
    final color = switch (option.isEnabled) {
      _ when widget.isSelected => colors.onBrandSoft,
      true => colors.ink,
      false => colors.lineStrong,
    };
    final icon = widget.isSelected
        ? const Icon(RealmIcons.check)
        : option.icon ?? (widget.hasMarks ? const SizedBox(width: 20) : null);
    final row = MergeSemantics(
      child: Semantics(
        role: SemanticsRole.menuItem,
        identifier: option.identifier,
        child: RealmPressable(
          key: option.key,
          autofocus: widget.autofocus,
          selected: widget.hasMarks ? widget.isSelected : null,
          onPressed: option.isEnabled
              ? () => Navigator.of(context).pop(option)
              : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            color: widget.isSelected ? colors.brandSoft : null,
            padding: const .symmetric(horizontal: 16, vertical: 8),
            child: IconTheme.merge(
              data: IconThemeData(color: color, size: 20),
              child: DefaultTextStyle(
                style: context.texts.label.copyWith(color: color),
                child: Row(
                  spacing: 12,
                  children: [
                    ?icon,
                    Expanded(child: option.child),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // Around all of the row, or screen readers do not get the language.
    return switch (option.locale) {
      final locale? => Semantics(
        localeForSubtree: locale,
        container: true,
        child: row,
      ),
      null => row,
    };
  }
}

/// A button that opens a menu, such as for what people can do with a row.
class RealmMenuButton<T> extends StatelessWidget {
  /// Creates a button that is only an icon.
  const RealmMenuButton({
    required this.tooltip,
    required this.options,
    required this.onSelected,
    super.key,
    this.icon = const Icon(RealmIcons.moreVertical),
    this.selected,
    this.color,
  }) : child = null;

  /// Creates a button with a text, or whatever else is in [child].
  const RealmMenuButton.text({
    required Widget this.child,
    required this.options,
    required this.onSelected,
    super.key,
    this.icon,
    this.selected,
  }) : tooltip = null,
       color = null;

  /// What the menu is for.
  final String? tooltip;

  /// The icon.
  final Widget? icon;

  /// The color of the icon, if it is not that of the quiet text.
  final Color? color;

  /// The text of the button.
  final Widget? child;

  /// What the menu offers.
  final List<RealmOption<T>> options;

  /// The one that has a check mark.
  final T? selected;

  /// Gets the choice. It is `null` while there is none.
  // ignore: unsafe_variance, as in every control that has a choice
  final ValueChanged<T>? onSelected;

  Future<void> _open(BuildContext context) async {
    final choice = await showRealmMenu(
      context: context,
      options: options,
      selected: selected,
    );
    if (choice != null && context.mounted) {
      onSelected?.call(choice.value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final open = onSelected == null ? null : () => _open(context).ignore();
    return switch (child) {
      final child? => RealmButton.quiet(
        onPressed: open,
        icon: icon,
        child: child,
      ),
      null => RealmIconButton(
        icon: icon!,
        tooltip: tooltip!,
        color: color,
        onPressed: open,
      ),
    };
  }
}
