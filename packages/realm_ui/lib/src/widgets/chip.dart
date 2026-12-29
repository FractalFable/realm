import 'package:flutter/widgets.dart';

import '../icons/realm_icons.dart';
import '../theme/realm_theme.dart';
import 'pressable.dart';
import 'tooltip.dart';

/// A small leaf that people can choose, such as an allergen, or one of a few
/// ways to look at a list.
class RealmChip extends StatelessWidget {
  /// Creates a chip that can be chosen.
  const RealmChip({
    required this.child,
    required bool this.selected,
    required this.onSelected,
    super.key,
    this.icon,
  }) : onPressed = null,
       tooltip = null;

  /// Creates a chip that does something.
  const RealmChip.action({
    required this.child,
    required this.onPressed,
    super.key,
    this.icon,
    this.tooltip,
  }) : selected = null,
       onSelected = null;

  /// Mostly a [Text].
  final Widget child;

  /// In front of [child]. A chosen chip shows a check mark there.
  final Widget? icon;

  /// Whether this is chosen.
  final bool? selected;

  /// Gets whether this is chosen from now on.
  final ValueChanged<bool>? onSelected;

  /// What happens, or `null` while it is not possible.
  final VoidCallback? onPressed;

  /// Says more than there is room for.
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final colors = style.colors;
    final isSelected = selected ?? false;
    final press = switch (onSelected) {
      final onSelected? => () => onSelected(!isSelected),
      null => onPressed,
    };
    final (background, foreground, line) = switch (press) {
      null when isSelected => (
        colors.sunken,
        colors.inkSoft,
        colors.lineStrong,
      ),
      null => (colors.surface, colors.inkSoft, colors.line),
      _ when isSelected && style.isInk => (
        colors.splash,
        colors.onSplash,
        colors.ink,
      ),
      _ when isSelected => (colors.brandSoft, colors.onBrandSoft, colors.brand),
      _ => (colors.surface, colors.ink, colors.lineStrong),
    };
    // Inside the control, so that it belongs to it.
    Widget explain(Widget child) => switch (tooltip) {
      final tooltip? => RealmTooltip(message: tooltip, child: child),
      null => child,
    };
    return RealmPressable.builder(
      onPressed: press,
      selected: selected,
      builder: (context, states) => explain(
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Padding(
            // The finger may miss by a little.
            padding: const .symmetric(vertical: 6),
            child: PressTint(
              states: states,
              part: .small,
              color: foreground,
              child: Container(
                constraints: const BoxConstraints(minHeight: 36),
                padding: const .symmetric(horizontal: 14, vertical: 6),
                decoration: style.plate(
                  .small,
                  color: background,
                  line: style.isInk ? null : line,
                  under: line,
                  reach: isSelected ? 3 : 1.5,
                ),
                child: IconTheme.merge(
                  data: IconThemeData(color: foreground, size: 18),
                  child: DefaultTextStyle(
                    style: context.texts.label.copyWith(color: foreground),
                    child: Row(
                      mainAxisSize: .min,
                      mainAxisAlignment: .center,
                      spacing: 6,
                      children: [
                        if (isSelected) const Icon(RealmIcons.check) else ?icon,
                        Flexible(child: child),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What a [RealmTag] says about something.
enum RealmTone {
  /// Nothing special.
  calm,

  /// The operator's color.
  brand,

  /// All is well.
  good,

  /// Somebody should look.
  attention,

  /// Something is wrong.
  bad,
}

/// A small label that only says something, such as the state of an order.
class RealmTag extends StatelessWidget {
  /// Creates a label.
  const RealmTag({
    required this.child,
    super.key,
    this.icon,
    this.tone = .calm,
  });

  /// Mostly a [Text].
  final Widget child;

  /// In front of [child].
  final Widget? icon;

  /// What this says.
  final RealmTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (background, foreground) = switch (tone) {
      .calm => (colors.sunken, colors.ink),
      .brand => (colors.brandSoft, colors.onBrandSoft),
      .good => (colors.leafSoft, colors.onLeafSoft),
      .attention => (colors.emberSoft, colors.onEmberSoft),
      .bad => (colors.dangerSoft, colors.onDangerSoft),
    };
    return Container(
      padding: const .symmetric(horizontal: 10, vertical: 4),
      decoration: RealmStyle.of(context).plate(.small, color: background),
      child: IconTheme.merge(
        data: IconThemeData(color: foreground, size: 16),
        child: DefaultTextStyle(
          style: context.texts.tiny.copyWith(color: foreground),
          child: Row(
            mainAxisSize: .min,
            spacing: 6,
            children: [
              ?icon,
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// One way of [RealmSegments].
@immutable
class RealmSegment<T> {
  /// Creates a way to choose [value].
  const RealmSegment({
    required this.value,
    required this.child,
    this.icon,
    this.key,
    this.identifier,
  });

  /// What this stands for.
  final T value;

  /// Mostly a [Text].
  final Widget child;

  /// In front of [child].
  final Widget? icon;

  /// The key of the control.
  final Key? key;

  /// How tests in a browser find the control.
  final String? identifier;
}

/// A few ways side by side, of which one is chosen, such as day, week, and
/// month.
class RealmSegments<T> extends StatelessWidget {
  /// Creates the row of [segments].
  const RealmSegments({
    required this.segments,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  /// The ways, from left to right.
  final List<RealmSegment<T>> segments;

  /// The one that is chosen.
  final T selected;

  /// Gets the new choice. It is `null` while there is no choice.
  // ignore: unsafe_variance, as in every control that has a choice
  final ValueChanged<T>? onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const .symmetric(vertical: 2),
      child: DecoratedBox(
        decoration: RealmStyle.of(context)
            .plate(.control, color: colors.sunken),
        child: Row(
          mainAxisSize: .min,
          children: [
            for (final segment in segments)
              Flexible(
                child: _SegmentButton(
                  key: segment.key,
                  segment: segment,
                  isSelected: segment.value == selected,
                  onPressed: switch (onSelected) {
                    final onSelected? => () {
                      // The chosen one again is no new choice.
                      if (segment.value != selected) {
                        onSelected(segment.value);
                      }
                    },
                    null => null,
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    required this.segment,
    required this.isSelected,
    required this.onPressed,
    super.key,
  });

  final RealmSegment<Object?> segment;
  final bool isSelected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final colors = style.colors;
    final (background, foreground, line) = switch (onPressed) {
      null when isSelected => (
        colors.surface,
        colors.inkSoft,
        colors.lineStrong,
      ),
      null => (null, colors.inkSoft, null),
      _ when isSelected && style.isInk => (
        colors.splash,
        colors.onSplash,
        colors.ink,
      ),
      _ when isSelected => (colors.brandSoft, colors.onBrandSoft, colors.brand),
      _ => (null, colors.ink, null),
    };
    return Semantics(
      identifier: segment.identifier,
      child: RealmPressable.builder(
        onPressed: onPressed,
        selected: isSelected,
        builder: (context, states) => PressTint(
          states: states,
          part: style.isInk ? .small : .control,
          color: foreground,
          child: Container(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            padding: const .symmetric(horizontal: 16, vertical: 8),
            decoration: style.plate(
              .control,
              color: background,
              line: style.isInk ? null : line,
              under: line,
            ),
            child: IconTheme.merge(
              data: IconThemeData(color: foreground, size: 18),
              child: DefaultTextStyle(
                style: context.texts.label.copyWith(color: foreground),
                textAlign: .center,
                child: Row(
                  mainAxisSize: .min,
                  mainAxisAlignment: .center,
                  spacing: 6,
                  children: [
                    ?segment.icon,
                    Flexible(child: segment.child),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
