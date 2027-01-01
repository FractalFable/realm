import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../../cubit/table_cubit.dart';
import '../../cubit/table_state.dart';
import '../reactions.dart';
import '../table_effects.dart';
import '../table_zones.dart';
import 'match_questions.dart';
import 'player_strip.dart';
import 'question_cards.dart';
import 'table_clocks.dart';
import 'table_menu.dart';
import 'table_status.dart';
import 'turn_buttons.dart';

/// The one bar at the top of a phone.
class const TopBar({
  required final TableActive active,
  required final CardCatalog catalog,
  required final TableIcons icons,
  final VoidCallback? onBack,
  final int Function()? nowMs,
  super.key,
}) extends StatelessWidget {
  static const height = 48.0;

  @override
  Widget build(BuildContext context) {
    final offline = offlineChip(context, active, nowMs);
    final clock = tableClocks(
      active,
      nowMs,
      style: context.texts.small.copyWith(color: context.colors.ink),
      isBelowOpponent: true,
    );
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            ?backButton(context, active, onBack),
            Expanded(
              child: Column(
                mainAxisAlignment: .center,
                children: [
                  Flexible(
                    child: PlayerStrip(
                      active: active,
                      board: active.topBoard,
                      handle: active.topHandle,
                      catalog: catalog,
                      inLine: true,
                    ),
                  ),
                  if (clock != null || offline != null)
                    Flexible(
                      child: FittedBox(
                        child: Row(spacing: 6, children: [?clock, ?offline]),
                      ),
                    ),
                ],
              ),
            ),
            ...icons.build(context),
          ],
        ),
      ),
    );
  }
}

/// The one bar at the bottom of a phone: what goes on, the player's Energy,
/// and the buttons. It is always as high, so that no card moves.
class const BottomBar({
  required final TableActive active,
  required final CardCatalog catalog,
  required final TableStatus status,

  /// Where the player takes Energy from, if not with a button.
  required final Widget? pool,

  /// Puts back what the player has taken from the [pool], if there is some.
  required final VoidCallback? onPutBack,

  /// Takes the rest of the [pool], if there is some.
  required final VoidCallback? onTakeAll,

  /// How much of the screen below the bar belongs to the phone, such as for the
  /// swipe that closes the app. The bar only gives it its color.
  required final double phoneEdge,
  super.key,
}) extends StatelessWidget {
  static double heightFor(double textScale) => 62 * textScale.clamp(1, 1.6);

  /// What waits to happen, and in which order. There is no room for it here.
  Future<void> _showTriggers(BuildContext context) => showRealmDialog<void>(
    context: context,
    builder: (dialogContext) => RealmDialog(
      title: Text(catalog.words.triggers),
      // They go on while people read.
      content: BlocBuilder<TableCubit, TableState>(
        bloc: context.read<TableCubit>(),
        builder: (_, state) => PendingTriggerQueueTray(
          active: state is TableActive ? state : active,
          catalog: catalog,
          compact: true,
        ),
      ),
      actions: [
        RealmButton.quiet(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final (background, foreground) = status.tone.colorsIn(context);
    final onPutBack = this.onPutBack;
    final triggers = active.projectedState.pendingTriggers.length;
    final style = texts.small.copyWith(
      color: foreground,
      fontWeight: .w700,
      height: 1.15,
    );
    final isOver = active.projectedState.isGameOver;
    final seated = isSeated(active);
    final energy = EffectAnchor(
      place: .energy(active.bottomSeat),
      child: EnergyCount(
        board: active.bottomBoard,
        label: catalog.words.energy,
      ),
    );
    final player = !seated
        // Nothing else names this player.
        ? PlayerStrip(
            active: active,
            board: active.bottomBoard,
            handle: active.bottomHandle,
            catalog: catalog,
            inLine: true,
          )
        : isOver
        ? null
        : energy;
    final below = [...status.badges, ?player];
    // What happens to the cards and which ones go together both count more than
    // the Energy, and there is no room for all three.
    final isChoice = status.note != null && status.count != null;
    Widget name = Text(
      status.title,
      key: const ValueKey('corsair_prompt_step_title'),
      maxLines: isChoice || status.note == null && status.turn == null ? 2 : 1,
      overflow: .ellipsis,
      style: style,
    );
    if (status.note != null && !isChoice) {
      // The number at the end of a card's name tells it from its namesakes.
      name = FittedBox(fit: .scaleDown, alignment: .centerLeft, child: name);
    }
    final title = switch (status.powers) {
      final sides? => BattlePowers(
        sides: sides,
        label: status.title,
        style: texts.name.copyWith(color: foreground, height: 1.15),
      ),
      null => Row(
        spacing: 6,
        children: [
          Flexible(child: Semantics(liveRegion: true, child: name)),
          if (status.count case final count?)
            Text(
              count,
              key: const ValueKey('corsair_target_count'),
              style: texts.tiny.copyWith(color: foreground),
            )
          else if (status.turn case final turn?)
            Flexible(
              child: FittedBox(
                fit: .scaleDown,
                child: Text(
                  turn,
                  style: texts.tiny.copyWith(color: foreground),
                ),
              ),
            ),
        ],
      ),
    };
    return LayoutBuilder(
      builder: (context, box) {
        final buttons = [
          if (onPutBack == null && (status.buttons.isNotEmpty || triggers > 0))
            FittedBox(
              fit: .scaleDown,
              child: Row(
                spacing: 6,
                children: [
                  if (triggers > 0)
                    RealmButton.quiet(
                      key: const ValueKey('corsair_show_triggers'),
                      onPressed: () => unawaited(_showTriggers(context)),
                      child: Text('${catalog.words.triggers} ($triggers)'),
                    ),
                  ...status.buttons,
                ],
              ),
            )
          else if (seated && !isOver)
            TurnButtons(active: active, catalog: catalog, pool: pool),
        ];
        return WaitingRing(
          isOn: status.isWaiting,
          color: status.tone.ringIn(context),
          child: Container(
            key: status.key,
            height: heightFor(MediaQuery.textScalerOf(context).scale(10) / 10),
            decoration: BoxDecoration(
              color: background,
              boxShadow: [
                if (phoneEdge > 0)
                  BoxShadow(color: background, offset: Offset(0, phoneEdge)),
              ],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: ReactionBubbleArea(
                    seat: active.bottomSeat,
                    handle: active.bottomHandle,
                    // The strip of a player who is only watched has its own.
                    reaction: seated ? active.emotes[active.bottomSeat] : null,
                    // Two powers take both lines, so the rest is beside them.
                    child: onPutBack != null
                        // Never where the end of the turn is, which a second
                        // tap would press. The cards show the question.
                        ? EffectAnchor(
                            place: .energy(active.bottomSeat),
                            child: FittedBox(
                              fit: .scaleDown,
                              alignment: .centerLeft,
                              child: Row(
                                mainAxisSize: .min,
                                spacing: 6,
                                children: [
                                  putBackButton(onPutBack),
                                  if (onTakeAll != null)
                                    takeAllButton(onTakeAll),
                                ],
                              ),
                            ),
                          )
                        : status.powers != null
                        ? Row(
                            spacing: 10,
                            children: [
                              title,
                              Flexible(
                                child: FittedBox(
                                  fit: .scaleDown,
                                  alignment: .centerLeft,
                                  child: Column(
                                    crossAxisAlignment: .start,
                                    spacing: 3,
                                    children: [
                                      if (status.badges.isNotEmpty)
                                        Row(
                                          spacing: 6,
                                          children: status.badges,
                                        ),
                                      ?player,
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: .start,
                            mainAxisAlignment: .center,
                            spacing: status.note == null ? 3 : 0,
                            children: [
                              Flexible(
                                // Two lines, next to one with the Energy.
                                flex: status.note == null || isChoice ? 2 : 1,
                                child: title,
                              ),
                              if (status.note case final note?)
                                Flexible(
                                  child: LayoutBuilder(
                                    builder: (context, line) => Row(
                                      spacing: 8,
                                      children: [
                                        Flexible(
                                          child: EffectText(
                                            note,
                                            words: catalog.words,
                                            key: const ValueKey(
                                              'corsair_status_note',
                                            ),
                                            maxLines: isChoice ? 1 : 2,
                                            style: texts.tiny.copyWith(
                                              color: foreground,
                                              height: 1.1,
                                            ),
                                          ),
                                        ),
                                        // Large text gets smaller where it does not fit.
                                        if (!isOver && !isChoice)
                                          ConstrainedBox(
                                            constraints: BoxConstraints(
                                              maxWidth: math.max(
                                                0,
                                                line.maxWidth - 8,
                                              ),
                                            ),
                                            child: FittedBox(
                                              fit: .scaleDown,
                                              child: energy,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                )
                              else if (below.isNotEmpty)
                                Flexible(
                                  child: FittedBox(
                                    fit: .scaleDown,
                                    alignment: .centerLeft,
                                    child: Row(spacing: 6, children: below),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ),
                for (final button in buttons)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * 0.62),
                    child: button,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
