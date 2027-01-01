import 'dart:math' as math;

import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_tile.dart';

/// A hidden hand, held like cards, with how many there are.
class const HandFan({
  required final int count,

  /// Whether it is the hand of the side at the bottom of the table.
  required final bool isMine,

  /// Whether there is little room for it.
  final bool isSmall = false,

  /// Whether it is to be seen from further away.
  final bool isLarge = false,
  super.key,
}) extends StatelessWidget {
  /// More than these would only be thinner, and the number says how many.
  static const _most = 10;

  @override
  Widget build(BuildContext context) {
    final (card, badge, number) = isLarge
        ? (const Size(42, 59), 52.0, 26.0)
        : isSmall
        ? (const Size(27, 38), 34.0, 18.0)
        : (const Size(34, 48), 40.0, 18.0);
    final shown = math.min(count, _most);
    final middle = (shown - 1) / 2;
    return Semantics(
      container: true,
      label: 'Hand: $count',
      excludeSemantics: true,
      child: RealmTooltip(
        message: 'Hand: $count',
        child: SizedBox(
          height: card.height + (isSmall ? 12 : 24),
          child: LayoutBuilder(
            builder: (_, box) {
              // The outer cards are turned, which makes them wider.
              final room = box.maxWidth - card.width - 20;
              final step = shown < 2
                  ? 0.0
                  : math.min(15, room / (shown - 1)).toDouble();
              final left = (box.maxWidth - card.width) / 2;
              // From -1 for the first card to 1 for the last one.
              double sideOf(int i) => middle == 0 ? 0 : (i - middle) / middle;
              return Stack(
                clipBehavior: .none,
                children: [
                  for (var i = 0; i < shown; i++)
                    Positioned(
                      left: left + (i - middle) * step,
                      top:
                          4 +
                          10 * math.min(1, middle / 3) * sideOf(i) * sideOf(i),
                      child: Transform.rotate(
                        angle: sideOf(i) * math.min(0.36, middle * 0.14),
                        child: CardBackTile(
                          isMine: isMine,
                          width: card.width,
                          height: card.height,
                        ),
                      ),
                    ),
                  Positioned(
                    left: count == 0
                        ? (box.maxWidth - badge) / 2
                        : math.min(
                            left + middle * step + card.width - badge / 2 - 6,
                            box.maxWidth - badge,
                          ),
                    bottom: 0,
                    width: badge,
                    height: badge,
                    child: CustomPaint(
                      painter: InkBurst(reach: badge / 2 + 1),
                      child: Center(
                        child: Text(
                          '$count',
                          textScaler: .noScaling,
                          style: context.texts.name.copyWith(
                            color: InkColors.ink,
                            fontSize: number,
                            fontWeight: .w800,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
