import 'package:flutter/widgets.dart';

import '../icons/realm_icons.dart';
import '../theme/realm_theme.dart';
import 'marks.dart';
import 'pressable.dart';
import 'toggle.dart';

/// A row with a [title], such as in a list.
class RealmTile extends StatelessWidget {
  /// Creates a row.
  const RealmTile({
    required this.title,
    super.key,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onPressed,
    this.isEnabled = true,
    this.selected,
    this.padding = const .symmetric(horizontal: 16),
    this.color,
  });

  /// Mostly a [Text].
  final Widget title;

  /// Below [title].
  final Widget? subtitle;

  /// In front, such as an [Icon].
  final Widget? leading;

  /// At the end, such as an [Icon] or a button.
  final Widget? trailing;

  /// What a tap on the row does, if anything.
  final VoidCallback? onPressed;

  /// Whether [onPressed] works now.
  final bool isEnabled;

  /// Whether this row is chosen, or `null` if rows cannot be.
  final bool? selected;

  /// Around the content.
  final EdgeInsetsGeometry padding;

  /// The color of text and icons, if it is not that of the page.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final row = _Row(
      leading: leading,
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      padding: padding,
      color: isEnabled ? color : context.colors.inkSoft,
      isSelected: selected ?? false,
    );
    return onPressed == null
        // Heard as one thing, but a button at the end stays one of its own.
        ? Semantics(container: true, selected: selected, child: row)
        : RealmPressable(
            onPressed: isEnabled ? onPressed : null,
            selected: selected,
            child: row,
          );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.title,
    required this.padding,
    this.leading,
    this.subtitle,
    this.trailing,
    this.color,
    this.isSelected = false,
  });

  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final colors = style.colors;
    final own = color ?? (isSelected ? colors.onBrandSoft : null);
    return ColoredBox(
      color: isSelected ? colors.brandSoft : colors.surface.withAlpha(0),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: padding.add(const .symmetric(vertical: 8)),
          child: IconTheme.merge(
            data: IconThemeData(color: own ?? colors.inkSoft, size: 24),
            child: Row(
              spacing: 16,
              children: [
                ?leading,
                Expanded(
                  child: Column(
                    mainAxisSize: .min,
                    crossAxisAlignment: .start,
                    spacing: 2,
                    children: [
                      DefaultTextStyle(
                        style: style.texts.label.copyWith(color: own),
                        child: title,
                      ),
                      if (subtitle case final subtitle?)
                        DefaultTextStyle(
                          style: style.texts.small.copyWith(color: own),
                          child: subtitle,
                        ),
                    ],
                  ),
                ),
                if (trailing case final trailing?)
                  DefaultTextStyle(
                    style: style.texts.label.copyWith(color: own),
                    child: trailing,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A row to switch something on or off. Works at once, without saving.
class RealmSwitchTile extends StatelessWidget {
  /// Creates a row with a switch.
  const RealmSwitchTile({
    required this.title,
    required this.value,
    required this.onChanged,
    super.key,
    this.subtitle,
    this.leading,
    this.padding = const .symmetric(horizontal: 16),
  });

  /// Mostly a [Text].
  final Widget title;

  /// Below [title].
  final Widget? subtitle;

  /// In front, such as an [Icon].
  final Widget? leading;

  /// Whether it is on.
  final bool value;

  /// Gets the new value. It is `null` while nobody can change it.
  final ValueChanged<bool>? onChanged;

  /// Around the content.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: RealmPressable(
      isButton: false,
      toggled: value,
      onPressed: switch (onChanged) {
        final onChanged? => () => onChanged(!value),
        null => null,
      },
      child: _Row(
        leading: leading,
        title: title,
        subtitle: subtitle,
        padding: padding,
        trailing: SwitchMark(isOn: value, isEnabled: onChanged != null),
      ),
    ),
  );
}

/// A row to tick.
class RealmCheckTile extends StatelessWidget {
  /// Creates a row with a checkbox in front.
  const RealmCheckTile({
    required this.title,
    required this.value,
    required this.onChanged,
    super.key,
    this.subtitle,
    this.isOneOfMany = false,
    this.padding = const .symmetric(horizontal: 16),
  });

  /// Mostly a [Text].
  final Widget title;

  /// Below [title].
  final Widget? subtitle;

  /// Whether ticking another one takes the tick away here. It looks like a
  /// [RealmRadioTile] then, but people can also take the tick away themselves.
  final bool isOneOfMany;

  /// Whether it is ticked.
  final bool value;

  /// Gets the new value. It is `null` while nobody can change it.
  final ValueChanged<bool>? onChanged;

  /// Around the content.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: RealmPressable(
      isButton: false,
      checked: value,
      onPressed: switch (onChanged) {
        final onChanged? => () => onChanged(!value),
        null => null,
      },
      child: _Row(
        leading: isOneOfMany
            ? RadioMark(isOn: value, isEnabled: onChanged != null)
            : CheckMark(isOn: value, isEnabled: onChanged != null),
        title: title,
        subtitle: subtitle,
        padding: padding,
      ),
    ),
  );
}

/// A row to choose one of a few, inside a [RadioGroup].
class RealmRadioTile<T> extends StatefulWidget {
  /// Creates a row that chooses [value].
  const RealmRadioTile({
    required this.title,
    required this.value,
    super.key,
    this.subtitle,
    this.padding = const .symmetric(horizontal: 16),
  });

  /// Mostly a [Text].
  final Widget title;

  /// Below [title].
  final Widget? subtitle;

  /// What this row stands for.
  final T value;

  /// Around the content.
  final EdgeInsetsGeometry padding;

  @override
  State<RealmRadioTile<T>> createState() => _RealmRadioTileState<T>();
}

class _RealmRadioTileState<T> extends State<RealmRadioTile<T>> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: RawRadio<T>(
      value: widget.value,
      groupRegistry: RadioGroup.maybeOf<T>(context),
      enabled: true,
      toggleable: false,
      autofocus: false,
      focusNode: _focus,
      mouseCursor: const WidgetStatePropertyAll(SystemMouseCursors.click),
      builder: (context, state) => PressTint(
        states: {...state.states, if (state.downPosition != null) .pressed},
        child: _Row(
          leading: RadioMark(isOn: state.value ?? false),
          title: widget.title,
          subtitle: widget.subtitle,
          padding: widget.padding,
        ),
      ),
    ),
  );
}

/// A choice without a row of its own, inside a [RadioGroup], for where another
/// control stands next to it.
class RealmRadio<T> extends StatefulWidget {
  /// Creates a control that chooses [value].
  const RealmRadio({required this.label, required this.value, super.key});

  /// What it chooses, for screen readers.
  final String label;

  /// What this stands for.
  final T value;

  @override
  State<RealmRadio<T>> createState() => _RealmRadioState<T>();
}

class _RealmRadioState<T> extends State<RealmRadio<T>> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      label: widget.label,
      child: RawRadio<T>(
        value: widget.value,
        groupRegistry: RadioGroup.maybeOf<T>(context),
        enabled: true,
        toggleable: false,
        autofocus: false,
        focusNode: _focus,
        mouseCursor: const WidgetStatePropertyAll(SystemMouseCursors.click),
        builder: (context, state) => PressTint(
          states: {...state.states, if (state.downPosition != null) .pressed},
          corners: const .all(.circular(24)),
          child: SizedBox.square(
            dimension: 48,
            child: Center(child: RadioMark(isOn: state.value ?? false)),
          ),
        ),
      ),
    ),
  );
}

/// A row that opens to show more rows below it.
class RealmExpansion extends StatefulWidget {
  /// Creates a row that is closed at first, unless [isOpen].
  const RealmExpansion({
    required this.title,
    required this.children,
    super.key,
    this.subtitle,
    this.trailing,
    this.isOpen = false,
    this.padding = const .symmetric(horizontal: 16),
  });

  /// Mostly a [Text].
  final Widget title;

  /// Below [title].
  final Widget? subtitle;

  /// At the end, such as a button. It is no part of what opens the row.
  final Widget? trailing;

  /// Whether the row is open at first.
  final bool isOpen;

  /// What is only there while the row is open.
  final List<Widget> children;

  /// Around the row.
  final EdgeInsetsGeometry padding;

  @override
  State<RealmExpansion> createState() => _RealmExpansionState();
}

class _RealmExpansionState extends State<RealmExpansion> {
  final _controller = ExpansibleController();

  @override
  void initState() {
    super.initState();
    if (widget.isOpen) {
      _controller.expand();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggle() =>
      _controller.isExpanded ? _controller.collapse() : _controller.expand();

  @override
  Widget build(BuildContext context) => Expansible(
    controller: _controller,
    // Or the keyboard gets to rows that nobody sees.
    maintainState: false,
    animationStyle: const AnimationStyle(duration: Duration(milliseconds: 180)),
    headerBuilder: (context, animation) => switch (widget.trailing) {
      final trailing? => Row(
        children: [
          Expanded(child: _header(animation)),
          trailing,
        ],
      ),
      null => _header(animation),
    },
    bodyBuilder: (context, animation) =>
        Column(crossAxisAlignment: .stretch, children: widget.children),
  );

  Widget _header(Animation<double> animation) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) => MergeSemantics(
      child: Semantics(
        expanded: _controller.isExpanded,
        child: RealmTile(
          title: widget.title,
          subtitle: widget.subtitle,
          padding: widget.padding,
          onPressed: _toggle,
          trailing: RotationTransition(
            turns: Tween<double>(begin: 0, end: 0.5).animate(animation),
            child: const Icon(RealmIcons.chevronDown),
          ),
        ),
      ),
    ),
  );
}
