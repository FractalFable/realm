import 'package:flutter/widgets.dart';

import '../theme/plates.dart';
import '../theme/realm_theme.dart';

/// Builds what [RealmPressable] looks like while it is, for example, pressed.
typedef PressableBuilder = Widget Function(
  BuildContext context,
  Set<WidgetState> states,
);

/// Hears of every press on a control below it, such as to play a sound. It does
/// not say which control it was. Around the whole app it also covers dialogs.
class PressListener extends InheritedWidget {
  /// Listens in [child].
  const PressListener({required this.onPress, required super.child, super.key});

  /// Called just before the control does what it is for.
  final VoidCallback onPress;

  @override
  bool updateShouldNotify(PressListener oldWidget) => false;
}

/// What every control in Realm is made of: something to tap, click, or reach
/// with the keyboard. It has no look of its own.
///
/// Use this only for a control that `realm_ui` does not have yet.
class RealmPressable extends StatefulWidget {
  /// Creates a control around [child], tinted while people touch it.
  RealmPressable({
    required this.onPressed,
    required Widget child,
    BorderRadius corners = .zero,
    RealmPart? part,
    super.key,
    this.onLongPress,
    this.onSecondaryPressed,
    this.focusNode,
    this.autofocus = false,
    this.isButton = true,
    this.selected,
    this.checked,
    this.toggled,
  }) : builder = ((context, states) => PressTint(
         states: states,
         corners: corners,
         part: part,
         child: child,
       ));

  /// Creates a control that looks as [builder] says.
  const RealmPressable.builder({
    required this.onPressed,
    required this.builder,
    super.key,
    this.onLongPress,
    this.onSecondaryPressed,
    this.focusNode,
    this.autofocus = false,
    this.isButton = true,
    this.selected,
    this.checked,
    this.toggled,
  });

  /// What happens, or `null` while it is not possible.
  final VoidCallback? onPressed;

  /// What happens after a long press.
  final VoidCallback? onLongPress;

  /// What happens after a click with the right mouse button. Only a shortcut,
  /// because nobody has it on a phone or by keyboard.
  final VoidCallback? onSecondaryPressed;

  /// Draws the control.
  final PressableBuilder builder;

  /// To move the focus here.
  final FocusNode? focusNode;

  /// Whether this has the focus at the start.
  final bool autofocus;

  /// Whether screen readers call it a button. Not for a switch or a checkbox.
  final bool isButton;

  /// Whether this is chosen, or `null` if it cannot be.
  final bool? selected;

  /// Whether this is ticked, or `null` if it cannot be.
  final bool? checked;

  /// Whether this is switched on, or `null` if it cannot be.
  final bool? toggled;

  @override
  State<RealmPressable> createState() => _RealmPressableState();
}

class _RealmPressableState extends State<RealmPressable> {
  bool _isHovered = false;
  bool _isPressed = false;
  bool _isFocused = false;

  late final _actions = <Type, Action<Intent>>{
    ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: _activate),
    ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
      onInvoke: _activate,
    ),
  };

  void _activate(Intent _) => _press();

  void _press() => _run(widget.onPressed);

  void _pressSecondary() => _run(widget.onSecondaryPressed);

  void _run(VoidCallback? action) {
    if (action != null) {
      Feedback.forTap(context).ignore();
      try {
        context.getInheritedWidgetOfExactType<PressListener>()?.onPress();
      } finally {
        action(); // Whatever the listener does.
      }
    }
  }

  void _setPressed({required bool isPressed}) {
    if (_isPressed != isPressed) {
      setState(() => _isPressed = isPressed);
    }
  }

  bool get _isEnabled => widget.onPressed != null || widget.onLongPress != null;

  @override
  void didUpdateWidget(RealmPressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isEnabled) {
      // Nobody says when the finger leaves a control that is off.
      _isPressed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEnabled = _isEnabled;
    return Semantics(
      container: true,
      button: widget.isButton,
      enabled: isEnabled,
      selected: widget.selected,
      checked: widget.checked,
      toggled: widget.toggled,
      child: FocusableActionDetector(
        enabled: isEnabled,
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        mouseCursor: isEnabled ? SystemMouseCursors.click : MouseCursor.defer,
        actions: _actions,
        onShowHoverHighlight: (value) => setState(() => _isHovered = value),
        onShowFocusHighlight: (value) => setState(() => _isFocused = value),
        child: GestureDetector(
          behavior: .opaque,
          onTap: widget.onPressed == null ? null : _press,
          onLongPress: widget.onLongPress,
          onSecondaryTap: widget.onSecondaryPressed == null
              ? null
              : _pressSecondary,
          onTapDown: isEnabled ? (_) => _setPressed(isPressed: true) : null,
          onTapUp: isEnabled ? (_) => _setPressed(isPressed: false) : null,
          onTapCancel: isEnabled ? () => _setPressed(isPressed: false) : null,
          // A press is no way to select text.
          child: SelectionContainer.disabled(
            child: widget.builder(context, {
              if (!isEnabled) .disabled,
              if (isEnabled && _isHovered) .hovered,
              if (isEnabled && _isPressed) .pressed,
              if (isEnabled && _isFocused) .focused,
              if (widget.selected ?? false) .selected,
            }),
          ),
        ),
      ),
    );
  }
}

/// Lays a breath of [color] over [child] while a control is touched.
class PressTint extends StatelessWidget {
  /// Creates the tint for a control in these [states].
  const PressTint({
    required this.states,
    required this.child,
    super.key,
    this.corners = .zero,
    this.part,
    this.color,
  });

  /// What happens to the control.
  final Set<WidgetState> states;

  /// The shape of the control, if it is none of the usual ones.
  final BorderRadius corners;

  /// The shape of the control, instead of [corners].
  final RealmPart? part;

  /// The color of the text on the control, or `null` for that of the page.
  final Color? color;

  /// The control.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final strength = switch (states) {
      _ when states.contains(WidgetState.pressed) => 0.14,
      _ when states.contains(WidgetState.hovered) => 0.07,
      _ when states.contains(WidgetState.focused) => 0.07,
      _ => 0.0,
    };
    final tint = (color ?? context.colors.ink).withValues(alpha: strength);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      foregroundDecoration: switch (part) {
        final part? => RealmStyle.of(context).plate(part, color: tint),
        null => BoxDecoration(color: tint, borderRadius: corners),
      },
      child: child,
    );
  }
}
