import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// The treasures of each player for the whole match, with the names of the
/// players. The first is the opponent.
typedef TreasureOwners = List<({String handle, List<Treasure> treasures})>;

/// Shows all treasures of [owners] with what they do.
Future<void> showTreasuresDialog(BuildContext context, TreasureOwners owners) =>
    showRealmDialog<void>(
      context: context,
      builder: (dialogContext) {
        final texts = dialogContext.texts;
        return RealmDialog(
          key: const ValueKey('corsair_treasures_dialog'),
          title: const Text('Treasures'),
          content: Column(
            crossAxisAlignment: .stretch,
            mainAxisSize: .min,
            spacing: 10,
            children: [
              for (final (index, (:handle, :treasures)) in owners.indexed)
                if (treasures.isNotEmpty) ...[
                  Padding(
                    padding: .only(top: index == 0 ? 0 : 10),
                    child: Semantics(
                      header: true,
                      child: Text(handle, style: texts.name),
                    ),
                  ),
                  for (final treasure in treasures)
                    Row(
                      crossAxisAlignment: .start,
                      spacing: 10,
                      children: [
                        Padding(
                          padding: const .only(top: 1),
                          child: _TreasureIcon(treasure, size: 20),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: .start,
                            spacing: 2,
                            children: [
                              Text(treasure.name, style: texts.label),
                              Text(treasure.text, style: texts.small),
                            ],
                          ),
                        ),
                      ],
                    ),
                ],
            ],
          ),
          actions: [
            Semantics(
              identifier: 'corsair_treasures_close',
              child: RealmButton.quiet(
                key: const ValueKey('corsair_treasures_close'),
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Close'),
              ),
            ),
          ],
        );
      },
    );

class const _TreasureIcon(final Treasure treasure, {required final double size})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Icon(
    treasure.isRare ? RealmIcons.sparkle : RealmIcons.package,
    size: size,
    color: treasure.isRare ? context.colors.ember : context.colors.brand,
  );
}

/// How many treasures a player has. A tap shows what they do.
class const TreasureCount({
  required final PlayerSeat seat,
  required final int count,
  required final VoidCallback onOpen,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'corsair_treasures_${seat.name}',
    child: RealmPressable(
      key: ValueKey('corsair_treasures_${seat.name}'),
      onPressed: onOpen,
      corners: Leaf.small,
      child: Padding(
        padding: const .symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: .min,
          spacing: 5,
          children: [
            Icon(RealmIcons.package, size: 18, color: context.colors.brand),
            Text(
              '$count ${count == 1 ? 'treasure' : 'treasures'}',
              style: context.texts.small.copyWith(color: context.colors.ink),
            ),
          ],
        ),
      ),
    ),
  );
}

/// What the treasures of a player do, in at most [rows] rows. A tap shows all
/// of it.
class const TreasureList({
  required final PlayerSeat seat,
  required final List<Treasure> treasures,
  required final int rows,
  required final VoidCallback onOpen,

  /// Whether each has more lines, and no icon, because they are short.
  final bool isNarrow = false,
  super.key,
}) extends StatelessWidget {
  /// How many rows fit beside a table that is [height] high, and leave room for
  /// the picture of a card.
  static int rowsFor(double height, {required double textScale}) =>
      math.max(0, (height - 640) ~/ (50 * textScale));

  /// Whether the most important thing, what they do, fits into [rows].
  static bool fits(List<Treasure> treasures, int rows) =>
      treasures.isNotEmpty && rows >= math.min(2, treasures.length);

  /// How many narrow rows fit into [height].
  static int narrowRowsFor(double height, {required double textScale}) =>
      math.max(0, height ~/ (74 * textScale));

  @override
  Widget build(BuildContext context) {
    final style = context.texts.small.copyWith(
      color: context.colors.ink,
      height: 1.25,
    );
    // The last row says how many are missing.
    final shown = treasures.length <= rows ? treasures.length : rows - 1;
    return Semantics(
      identifier: 'corsair_treasures_${seat.name}',
      child: RealmPressable(
        key: ValueKey('corsair_treasures_${seat.name}'),
        onPressed: onOpen,
        corners: Leaf.small,
        child: Padding(
          padding: const .symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 6,
            children: [
              for (final treasure in treasures.take(shown))
                Row(
                  crossAxisAlignment: .start,
                  spacing: 6,
                  children: [
                    if (!isNarrow) _TreasureIcon(treasure, size: 18),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${treasure.name}: ',
                              style: const TextStyle(fontWeight: .w700),
                            ),
                            TextSpan(text: treasure.text),
                          ],
                        ),
                        maxLines: isNarrow ? 4 : 3,
                        overflow: .ellipsis,
                        style: style,
                      ),
                    ),
                  ],
                ),
              if (shown < treasures.length)
                Text('+ ${treasures.length - shown} more', style: style),
            ],
          ),
        ),
      ),
    );
  }
}
