import 'package:flutter/widgets.dart';

import '../icons/realm_icons.dart';
import '../theme/leaf.dart';
import '../theme/realm_theme.dart';
import 'pressable.dart';

const _quick = Duration(milliseconds: 150);

/// A switch without a row of its own, for where there is no room for one.
class RealmSwitch extends StatelessWidget {
  /// Creates a switch.
  const RealmSwitch({
    required this.label,
    required this.value,
    required this.onChanged,
    super.key,
  });

  /// What it switches, for screen readers.
  final String label;

  /// Whether it is on.
  final bool value;

  /// Gets the new value. It is `null` while nobody can change it.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => RealmPressable.builder(
    isButton: false,
    toggled: value,
    onPressed: switch (onChanged) {
      final onChanged? => () => onChanged(!value),
      null => null,
    },
    builder: (context, states) => Semantics(
      label: label,
      child: SizedBox(
        width: 60,
        height: 48,
        child: Center(
          child: PressTint(
            states: states,
            part: .control,
            child: SwitchMark(isOn: value, isEnabled: onChanged != null),
          ),
        ),
      ),
    ),
  );
}

/// How a switch looks: a leaf that floats from one side to the other.
class SwitchMark extends StatelessWidget {
  /// Creates the picture of a switch.
  const SwitchMark({required this.isOn, required this.isEnabled, super.key});

  /// Whether it is on.
  final bool isOn;

  /// Whether people can change it.
  final bool isEnabled;

  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final colors = style.colors;
    final line = switch (isOn) {
      _ when !isEnabled => colors.line,
      true => colors.brand,
      false => colors.lineStrong,
    };
    final isFull = isOn && isEnabled;
    return AnimatedContainer(
      duration: _quick,
      width: 52,
      height: 30,
      padding: const .all(3),
      alignment: isOn ? Alignment.centerRight : Alignment.centerLeft,
      decoration: style.plate(
        .control,
        color: isFull ? colors.splash : colors.sunken,
        line: line,
        width: 1.5,
        under: isFull ? colors.ink : null,
        reach: 2,
      ),
      child: AnimatedContainer(
        duration: _quick,
        width: 24,
        decoration: style.isInk
            ? style.plate(.small, color: isFull ? colors.onSplash : line)
            : BoxDecoration(
                color: isFull ? colors.onSplash : line,
                borderRadius: Leaf.radius(14),
              ),
        child: isOn
            ? Icon(
                RealmIcons.check,
                size: 14,
                color: isFull ? colors.splash : colors.sunken,
              )
            : null,
      ),
    );
  }
}
