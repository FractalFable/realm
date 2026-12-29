import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme/leaf.dart';
import '../theme/plates.dart';
import '../theme/realm_theme.dart';

/// Picks a whole number between 0 and [max] by moving a leaf along a line.
class RealmSlider extends StatelessWidget {
  /// Creates the line.
  const RealmSlider({
    required this.label,
    required this.value,
    required this.max,
    required this.onChanged,
    super.key,
  });

  /// What the number is, for screen readers.
  final String label;

  /// The number now.
  final int value;

  /// The highest number.
  final int max;

  /// Gets the new number. It is `null` while nobody can change it.
  final ValueChanged<int>? onChanged;

  static const double _thumb = 24;

  void _set(int next) {
    final number = next.clamp(0, max);
    if (number != value) {
      onChanged?.call(number);
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final next = switch (event.logicalKey) {
      _ when event is KeyUpEvent || onChanged == null => null,
      .arrowLeft || .arrowDown => value - 1,
      .arrowRight || .arrowUp => value + 1,
      .home => 0,
      .end => max,
      _ => null,
    };
    if (next == null) {
      return .ignored;
    }
    _set(next);
    return .handled;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isEnabled = onChanged != null && max > 0;
    final part = max == 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
    final color = isEnabled ? colors.brand : colors.lineStrong;
    return Semantics(
      container: true,
      slider: true,
      enabled: isEnabled,
      label: label,
      value: '$value',
      increasedValue: '${(value + 1).clamp(0, max)}',
      decreasedValue: '${(value - 1).clamp(0, max)}',
      onIncrease: isEnabled ? () => _set(value + 1) : null,
      onDecrease: isEnabled ? () => _set(value - 1) : null,
      child: Focus(
        canRequestFocus: isEnabled,
        onKeyEvent: _onKey,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.hasBoundedWidth
                ? math.max(constraints.maxWidth, _thumb + 1)
                : 240.0;
            final room = width - _thumb;
            void follow(Offset finger) =>
                _set(((finger.dx - _thumb / 2) / room * max).round());
            return GestureDetector(
              behavior: .opaque,
              excludeFromSemantics: true,
              // Not when the finger comes down, because it may scroll the page.
              onTapUp: isEnabled
                  ? (details) => follow(details.localPosition)
                  : null,
              onHorizontalDragStart: isEnabled
                  ? (details) => follow(details.localPosition)
                  : null,
              onHorizontalDragUpdate: isEnabled
                  ? (details) => follow(details.localPosition)
                  : null,
              child: SizedBox(
                width: width,
                height: 48,
                child: Stack(
                  alignment: .centerLeft,
                  children: [
                    _line(colors.lineStrong, width),
                    _line(color, _thumb / 2 + room * part),
                    Positioned(
                      left: room * part,
                      child: Container(
                        width: _thumb,
                        height: _thumb,
                        decoration: RealmStyle.of(context).isInk
                            ? InkDecoration(
                                cut: .small,
                                color: color,
                                under: colors.ink,
                                reach: 2,
                              )
                            : BoxDecoration(
                                color: color,
                                borderRadius: Leaf.radius(14),
                                border: Border.all(
                                  color: colors.surface,
                                  width: 2,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  static Widget _line(Color color, double width) => Container(
    width: width,
    height: 4,
    decoration: BoxDecoration(color: color, borderRadius: Leaf.radius(2)),
  );
}
