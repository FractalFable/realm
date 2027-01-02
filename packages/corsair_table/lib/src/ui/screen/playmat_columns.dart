import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../../cubit/table_cubit.dart';
import '../../cubit/table_state.dart';
import '../card_sort.dart';
import '../hand_fan.dart';
import '../reactions.dart';
import '../table_effects.dart';
import '../table_treasures.dart';
import 'hand_sort_button.dart';
import 'player_strip.dart';
import 'side_rail.dart';
import 'table_menu.dart';
import 'table_messages.dart';
import 'table_status.dart';
import 'turn_buttons.dart';

/// The column on the left of two playmats: who plays on each of them, and the
/// own hand in the lower corner.
class const PlaymatHandColumn({
  required final TableActive active,
  required final CardCatalog catalog,

  /// The own cards.
  required final Widget? hand,
  required final CardSort handSort,
  required final ValueChanged<CardSort> onSortHand,
  required final Map<PlayerSeat, List<Treasure>> treasures,

  /// Shows all of [treasures]. `null` if there are none.
  required final VoidCallback? onOpenTreasures,
  required final double width,
  final VoidCallback? onBack,
  final int Function()? nowMs,
  super.key,
}) extends StatelessWidget {
  Widget _name(BuildContext context, PlayerSeat seat, String handle) =>
      ReactionBubbleArea(
        seat: seat,
        handle: handle,
        reaction: active.emotes[seat],
        child: Align(
          alignment: .centerLeft,
          heightFactor: 1,
          child: NamePlate(
            active: active,
            seat: seat,
            handle: handle,
            width: math.min(width * 0.7, 220),
          ),
        ),
      );

  Widget? _treasureCount(PlayerSeat seat) =>
      switch ((treasures[seat]?.length ?? 0, onOpenTreasures)) {
        (final count, final onOpen?) when count > 0 => InkPlate.tag(
          child: TreasureCount(seat: seat, count: count, onOpen: onOpen),
        ),
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final theirs = treasures[active.topSeat] ?? const <Treasure>[];
    return LayoutBuilder(
      builder: (context, box) {
        final rows = TreasureList.narrowRowsFor(
          box.maxHeight / 2 - 130,
          textScale: MediaQuery.textScalerOf(context).scale(10) / 10,
        );
        final onOpen = onOpenTreasures;
        return Column(
          children: [
            Expanded(
              child: InkTheme(
                builder: (ink) => Column(
                  crossAxisAlignment: .start,
                  spacing: 10,
                  children: [
                    if (backButton(ink, active, onBack) case final back?)
                      InkPlate.back(child: back),
                    _name(ink, active.topSeat, active.topHandle),
                    if (offlineChip(ink, active, nowMs) case final chip?)
                      FittedBox(fit: .scaleDown, child: chip),
                    if (onOpen != null && TreasureList.fits(theirs, rows))
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 340),
                          child: InkPlate.tag(
                            child: TreasureList(
                              seat: active.topSeat,
                              treasures: theirs,
                              rows: rows,
                              onOpen: onOpen,
                            ),
                          ),
                        ),
                      )
                    else
                      ?_treasureCount(active.topSeat),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  const SizedBox(height: 8),
                  InkTheme(
                    builder: (ink) => Row(
                      spacing: 8,
                      children: [
                        Flexible(
                          child: _name(
                            ink,
                            active.bottomSeat,
                            active.bottomHandle,
                          ),
                        ),
                        ?_treasureCount(active.bottomSeat),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Align(
                    alignment: .centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: HandSortButton(
                        sort: handSort,
                        words: catalog.words,
                        onSort: onSortHand,
                      ),
                    ),
                  ),
                  if (hand case final hand?)
                    // Beside the mats, also on a very wide page.
                    Align(
                      alignment: .bottomRight,
                      heightFactor: 1,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: math.max(400, box.maxHeight * 0.85),
                        ),
                        // A fan goes a little lower at its sides.
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(6, 0, 8, 16),
                          child: hand,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The column on the right of two playmats: the hand of the opponent, the log,
/// what the match asks, and the end of the turn.
class const PlaymatLogColumn({
  required final TableActive active,
  required final CardCatalog catalog,
  required final TableStatus status,
  required final TableIcons icons,
  required final Widget log,
  required final ValueChanged<String> onPlay,

  /// Whether the player takes Energy from their mat, and not with a button.
  required final bool hasPool,

  /// Takes all of it at once. `null` while there is nothing to take.
  required final VoidCallback? onTakeAll,

  /// Whether the abilities of a card in play are on the card itself.
  required final bool hasCardButtons,
  final int Function()? nowMs,
  super.key,
}) extends StatelessWidget {
  /// What is always free below the log, so that a short question does not change
  /// its size.
  static const _statusHeight = 96.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    final top = active.topBoard;
    return ColoredBox(
      color: colors.ground,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            Wrap(alignment: .end, children: icons.build(context)),
            if (top.visibleHand == null)
              EffectAnchor(
                place: .hand(top.seat),
                child: HandFan(
                  count: pilesSeen(context, top).hand,
                  isMine: false,
                  isLarge: true,
                ),
              ),
            if (active.reconnecting) const ReconnectingBanner(),
            if (active.errorBanner case final message?)
              ErrorBanner(
                message: message,
                isBrief: active.isErrorBrief,
                count: active.errorCount,
                maxLines: 3,
                onDismiss: context.read<TableCubit>().clearErrorBanner,
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => Column(
                  crossAxisAlignment: .stretch,
                  spacing: 8,
                  children: [
                    Expanded(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: colors.line),
                        ),
                        child: log,
                      ),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: _statusHeight * scale,
                        // The title and a line of the log stay in sight.
                        maxHeight: math.max(
                          _statusHeight * scale,
                          box.maxHeight - 120,
                        ),
                      ),
                      child: Align(
                        alignment: .bottomCenter,
                        heightFactor: 1,
                        child: SingleChildScrollView(
                          reverse: true,
                          child: RailActions(
                            active: active,
                            catalog: catalog,
                            status: status,
                            onPlay: onPlay,
                            isRoomy: true,
                            hasCardButtons: hasCardButtons,
                            isTall: box.maxHeight >= 420,
                            nowMs: nowMs,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!active.projectedState.isGameOver) ...[
              // Always as high, so that nothing moves while the bot plays.
              SizedBox(
                height: 48,
                child: Center(
                  child: active.opponentActing
                      ? skipButton(context)
                      : hasPool
                      ? takeAllButton(onTakeAll)
                      : giveButton(context, active, catalog),
                ),
              ),
              endTurnButton(context, active, catalog),
            ],
          ],
        ),
      ),
    );
  }
}
