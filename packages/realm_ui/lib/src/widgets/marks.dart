import 'package:flutter/widgets.dart';

import '../icons/realm_icons.dart';
import '../theme/leaf.dart';
import '../theme/realm_theme.dart';

const _quick = Duration(milliseconds: 150);

/// How a checkbox looks.
class CheckMark extends StatelessWidget {
  /// Creates the picture of a checkbox.
  const CheckMark({required this.isOn, required this.isEnabled, super.key});

  /// Whether it is ticked.
  final bool isOn;

  /// Whether people can change it.
  final bool isEnabled;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = isEnabled ? colors.brand : colors.lineStrong;
    return AnimatedContainer(
      duration: _quick,
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: isOn ? color : colors.surface,
        borderRadius: Leaf.radius(9),
        border: Border.all(color: isOn ? color : colors.lineStrong, width: 1.5),
      ),
      child: isOn
          ? Icon(
              RealmIcons.check,
              size: 17,
              color: isEnabled ? colors.onBrand : colors.surface,
            )
          : null,
    );
  }
}

/// How one of a few choices looks.
class RadioMark extends StatelessWidget {
  /// Creates the picture of a choice.
  const RadioMark({required this.isOn, super.key, this.isEnabled = true});

  /// Whether it is chosen.
  final bool isOn;

  /// Whether people can choose it.
  final bool isEnabled;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AnimatedContainer(
      duration: _quick,
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: .circle,
        color: isEnabled ? colors.surface : colors.sunken,
        border: Border.all(
          color: isOn && isEnabled ? colors.brand : colors.lineStrong,
          width: isOn ? 7 : 1.5,
        ),
      ),
    );
  }
}
