import 'package:flutter/widgets.dart';

import '../theme/realm_colors.dart';
import '../theme/realm_theme.dart';
import 'pressable.dart';
import 'tooltip.dart';

enum _Kind { main, soft, outline, quiet, danger }

/// A button. Give a page at most one main [RealmButton], and use the other
/// kinds for what matters less.
class RealmButton extends StatelessWidget {
  /// Creates the button for the main action.
  const RealmButton({
    required this.onPressed,
    required this.child,
    super.key,
    this.icon,
    this.focusNode,
    this.autofocus = false,
  }) : _kind = .main;

  /// Creates a button for something that is as good.
  const RealmButton.soft({
    required this.onPressed,
    required this.child,
    super.key,
    this.icon,
    this.focusNode,
    this.autofocus = false,
  }) : _kind = .soft;

  /// Creates a button for another way.
  const RealmButton.outline({
    required this.onPressed,
    required this.child,
    super.key,
    this.icon,
    this.focusNode,
    this.autofocus = false,
  }) : _kind = .outline;

  /// Creates a button that hardly shows, such as to cancel.
  const RealmButton.quiet({
    required this.onPressed,
    required this.child,
    super.key,
    this.icon,
    this.focusNode,
    this.autofocus = false,
  }) : _kind = .quiet;

  /// Creates a button that takes something away for good.
  const RealmButton.danger({
    required this.onPressed,
    required this.child,
    super.key,
    this.icon,
    this.focusNode,
    this.autofocus = false,
  }) : _kind = .danger;

  /// What happens, or `null` while it is not possible.
  final VoidCallback? onPressed;

  /// Mostly a [Text].
  final Widget child;

  /// In front of [child].
  final Widget? icon;

  /// To move the focus here.
  final FocusNode? focusNode;

  /// Whether this has the focus at the start.
  final bool autofocus;

  final _Kind _kind;

  /// The paper, what is on it, the line around it, and the paper below it.
  static (Color?, Color, Color?, Color?) _look(
    RealmStyle style,
    _Kind kind, {
    required bool isEnabled,
  }) {
    final colors = style.colors;
    if (style.isInk) {
      final isDark = style.brightness == .dark;
      return switch (kind) {
        .quiet => (null, isEnabled ? colors.brand : colors.inkSoft, null, null),
        _ when !isEnabled => (colors.sunken, colors.inkSoft, null, null),
        .main => (colors.splash, colors.onSplash, null, colors.ink),
        .soft when isDark => (colors.ground, colors.ink, null, colors.splash),
        .soft => (colors.ink, colors.raised, null, colors.splash),
        .outline => (colors.surface, colors.ink, null, colors.lineStrong),
        .danger => (colors.danger, colors.onDanger, null, colors.ink),
      };
    }
    final (background, foreground, line) = _leaf(
      colors,
      kind,
      isEnabled: isEnabled,
    );
    return (background, foreground, line, null);
  }

  static (Color?, Color, Color?) _leaf(
    RealmColors colors,
    _Kind kind, {
    required bool isEnabled,
  }) => switch (kind) {
    _Kind.outline when !isEnabled => (null, colors.inkSoft, colors.line),
    _Kind.quiet when !isEnabled => (null, colors.inkSoft, null),
    _ when !isEnabled => (colors.sunken, colors.inkSoft, null),
    _Kind.main => (colors.brand, colors.onBrand, null),
    _Kind.soft => (colors.leafSoft, colors.onLeafSoft, null),
    _Kind.outline => (null, colors.brand, colors.lineStrong),
    _Kind.quiet => (null, colors.brand, null),
    _Kind.danger => (colors.danger, colors.onDanger, null),
  };

  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final (background, foreground, line, under) = _look(
      style,
      _kind,
      isEnabled: onPressed != null,
    );
    return RealmPressable.builder(
      onPressed: onPressed,
      focusNode: focusNode,
      autofocus: autofocus,
      builder: (context, states) => Padding(
        // The finger may miss by a little.
        padding: const .symmetric(vertical: 2),
        child: PressTint(
          states: states,
          part: .control,
          color: foreground,
          child: Container(
            constraints: const BoxConstraints(minWidth: 64, minHeight: 44),
            padding: .symmetric(
              horizontal: _kind == .quiet ? 14 : 20,
              vertical: 8,
            ),
            decoration: style.plate(
              .control,
              color: background,
              line: line,
              under: under,
            ),
            child: _Content(icon: icon, color: foreground, child: child),
          ),
        ),
      ),
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({
    required this.icon,
    required this.color,
    required this.child,
  });

  final Widget? icon;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => IconTheme.merge(
    data: IconThemeData(color: color, size: 20),
    child: DefaultTextStyle(
      style: context.texts.label.copyWith(color: color),
      textAlign: .center,
      child: Row(
        mainAxisSize: .min,
        mainAxisAlignment: .center,
        spacing: 8,
        children: [
          ?icon,
          Flexible(child: child),
        ],
      ),
    ),
  );
}

/// A button that is only an icon. Its [tooltip] is also what screen readers
/// say.
class RealmIconButton extends StatelessWidget {
  /// Creates a button with an [icon].
  const RealmIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    super.key,
    this.focusNode,
    this.autofocus = false,
    this.color,
  }) : _isMain = false;

  /// Creates a button with an [icon] for the main action.
  const RealmIconButton.main({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    super.key,
    this.focusNode,
    this.autofocus = false,
  }) : _isMain = true,
       color = null;

  /// The icon.
  final Widget icon;

  /// What the button does.
  final String tooltip;

  /// What happens, or `null` while it is not possible.
  final VoidCallback? onPressed;

  /// To move the focus here.
  final FocusNode? focusNode;

  /// Whether this has the focus at the start.
  final bool autofocus;

  /// The color of the icon, if it is not that of the other icons around it.
  final Color? color;

  final bool _isMain;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final foreground = switch (onPressed) {
      null => colors.lineStrong,
      _ when _isMain => colors.onSplash,
      _ => color ?? IconTheme.of(context).color ?? colors.inkSoft,
    };
    return RealmPressable.builder(
      onPressed: onPressed,
      focusNode: focusNode,
      autofocus: autofocus,
      // Inside, so that it names the button.
      builder: (context, states) => RealmTooltip(
        message: tooltip,
        child: SizedBox.square(
          dimension: 48,
          child: Padding(
            padding: const .all(3),
            child: PressTint(
              states: states,
              part: .small,
              color: foreground,
              child: DecoratedBox(
                decoration: RealmStyle.of(context).plate(
                  .small,
                  color: switch (onPressed) {
                    _ when !_isMain => null,
                    null => colors.sunken,
                    _ => colors.splash,
                  },
                ),
                child: Center(
                  child: IconTheme.merge(
                    data: IconThemeData(color: foreground, size: 24),
                    child: icon,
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
