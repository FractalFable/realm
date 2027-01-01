import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../../cubit/table_cubit.dart';
import '../../cubit/table_state.dart';
import '../card_preview.dart';
import '../card_sort.dart';
import '../table_treasures.dart';
import 'hand_cards.dart';
import 'match_questions.dart';
import 'player_strip.dart';
import 'question_cards.dart';
import 'table_clocks.dart';
import 'table_menu.dart';
import 'table_messages.dart';
import 'table_status.dart';
import 'turn_buttons.dart';

/// Everything that is not a card, in a column beside the table: the opponent at
/// the top, the player at the bottom, and between them what a card says and what
/// there is to do.
class const SideRail({
  required final TableActive active,
  required final CardCatalog catalog,
  required final TableStatus status,
  required final TableIcons icons,
  required final CardSort handSort,
  required final ValueChanged<CardSort> onSortHand,
  required final ValueChanged<String> onPlay,

  /// Where the player takes Energy from, if not with a button.
  required final Widget? pool,

  /// Whether it is high enough to show a card.
  required final bool isRoomy,

  /// Whether the abilities of a card in play are on the card itself.
  required final bool hasCardButtons,

  /// Whether it is so high that each button gets a line.
  required final bool isTall,
  required final Map<PlayerSeat, List<Treasure>> treasures,

  /// How many treasures of the opponent there is room for, with what they do.
  required final int treasureRows,

  /// Shows all of [treasures]. `null` if there are none, or no room for them.
  required final VoidCallback? onOpenTreasures,
  final VoidCallback? onBack,
  final int Function()? nowMs,
  super.key,
}) extends StatelessWidget {
  /// How wide it is on a page that is [width] wide.
  static double widthFor(double width) => (width * 0.155).clamp(212, 380);

  /// Whether five buttons of 48 pixels fit beside each other, with the padding.
  static bool hasRoomToMark(double width) => widthFor(width) >= 5 * 48 + 16;

  /// The card that the question is about, or that is chosen.
  PreviewedCard? _card() {
    final view = active.projectedState;
    final source = switch (askedOf(active)) {
      LifeTriggerPrompt(:final lifeCard) when isTall => lifeCard.cardId,
      ConfirmAbilityPrompt(:final trigger, :final others)
          when others.every((t) => t.sourceCardId == trigger.sourceCardId) =>
        trigger.sourceCardId,
      ChooseOptionPrompt(:final sourceInstanceId) ||
      SelectTargetsPrompt(
        :final sourceInstanceId,
      ) => cardOfPrompt(view, sourceInstanceId)?.cardId,
      _ => null,
    };
    if (source != null) {
      return PreviewedCard(
        definition: catalog.require(source),
        words: catalog.words,
      );
    }
    final id =
        active.selectedHandInstanceId ?? active.selectedAttackerInstanceId;
    final card = id == null ? null : cardOfPrompt(view, id);
    if (card == null) return null;
    final inPlay = view.findInPlay(card.instanceId);
    final definition = catalog.require(card.cardId);
    return PreviewedCard(
      definition: definition,
      words: catalog.words,
      power: inPlay == null
          ? null
          : view.effectivePower(inPlay.$1, card, catalog),
      cost: definition.cost == null
          ? null
          : id == active.selectedHandInstanceId
          ? view.playCost(active.bottomSeat, card, catalog)
          : view.effectiveCost(card, catalog),
      grantedKeywords: inPlay == null
          ? const {}
          : view.grantedKeywords(card, catalog),
    );
  }

  Widget? _treasureCount(PlayerSeat seat) =>
      switch ((treasures[seat]?.length ?? 0, onOpenTreasures)) {
        (final count, final onOpen?) when count > 0 => TreasureCount(
          seat: seat,
          count: count,
          onOpen: onOpen,
        ),
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final seated = isSeated(active);
    final theirs = treasures[active.topSeat] ?? const <Treasure>[];
    final listsTheirs = TreasureList.fits(theirs, treasureRows);
    const icon = Icon(RealmIcons.arrowsDownUp);
    final sorts = [
      for (final sort in CardSort.values)
        RealmOption(
          key: ValueKey('corsair_hand_sort_${sort.name}'),
          identifier: 'corsair_hand_sort_${sort.name}',
          value: sort,
          child: Text(sort.labelIn(catalog.words, unsorted: 'As drawn')),
        ),
    ];
    final sort = Semantics(
      identifier: 'corsair_hand_sort',
      child: handSort == .none
          ? RealmMenuButton<CardSort>(
              key: const ValueKey('corsair_hand_sort'),
              tooltip: 'Sort hand',
              icon: icon,
              selected: handSort,
              onSelected: onSortHand,
              options: sorts,
            )
          // It stays on, so it says how the hand is sorted.
          : RealmMenuButton<CardSort>.text(
              key: const ValueKey('corsair_hand_sort'),
              icon: icon,
              selected: handSort,
              onSelected: onSortHand,
              options: sorts,
              child: Text(
                handSort.labelIn(catalog.words, unsorted: ''),
                semanticsLabel:
                    'Hand sorted by '
                    '${handSort.labelIn(catalog.words, unsorted: '')}',
              ),
            ),
    );
    return ColoredBox(
      color: context.colors.ground,
      child: Padding(
        padding: isRoomy
            ? const EdgeInsets.fromLTRB(8, 4, 8, 8)
            : const EdgeInsets.all(4),
        child: RealmBarsAndBody(
          minBodyHeight: 56,
          header: Column(
            crossAxisAlignment: .stretch,
            spacing: isRoomy ? 8 : 4,
            children: [
              Row(
                children: [
                  ?backButton(context, active, onBack),
                  const Spacer(),
                  ...icons.build(context),
                ],
              ),
              PlayerStrip(
                active: active,
                board: active.topBoard,
                handle: active.topHandle,
                catalog: catalog,
                inLine: false,
                isLarge: isRoomy,
                besideEnergy: listsTheirs
                    ? null
                    : _treasureCount(active.topSeat),
              ),
              if (onOpenTreasures case final onOpen? when listsTheirs)
                TreasureList(
                  seat: active.topSeat,
                  treasures: theirs,
                  rows: treasureRows,
                  onOpen: onOpen,
                ),
              if (offlineChip(context, active, nowMs) case final chip?)
                Align(
                  alignment: .centerLeft,
                  child: FittedBox(child: chip),
                ),
              if (active.reconnecting) const ReconnectingBanner(),
              if (active.errorBanner case final message?)
                ErrorBanner(
                  message: message,
                  isBrief: active.isErrorBrief,
                  count: active.errorCount,
                  // Large text needs more lines to say the same.
                  maxLines: MediaQuery.textScalerOf(context)
                      .scale(isRoomy ? 4 : 2)
                      .round(),
                  onDismiss: context.read<TableCubit>().clearErrorBanner,
                ),
            ],
          ),
          body: Padding(
            padding: .symmetric(vertical: isRoomy ? 8 : 4),
            child: LayoutBuilder(
              builder: (context, box) => Column(
                crossAxisAlignment: .stretch,
                mainAxisAlignment: .end,
                spacing: 8,
                children: [
                  if (isRoomy)
                    Expanded(
                      child: switch (_card()) {
                        final card? => DockedCardPreview(card: card),
                        null => const SizedBox.shrink(),
                      },
                    ),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: math.max(0, box.maxHeight - 8),
                    ),
                    child: SingleChildScrollView(
                      reverse: true,
                      child: _RailActions(
                        active: active,
                        catalog: catalog,
                        status: status,
                        onPlay: onPlay,
                        isRoomy: isRoomy,
                        hasCardButtons: hasCardButtons,
                        isTall: isTall,
                        nowMs: nowMs,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          footer: Column(
            crossAxisAlignment: .stretch,
            spacing: isRoomy ? 8 : 4,
            children: [
              PlayerStrip(
                active: active,
                board: active.bottomBoard,
                handle: active.bottomHandle,
                catalog: catalog,
                inLine: false,
                isLarge: isRoomy,
                trailing: seated ? sort : null,
                besideEnergy: _treasureCount(active.bottomSeat),
              ),
              if (seated && !active.projectedState.isGameOver)
                TurnButtons(
                  active: active,
                  catalog: catalog,
                  stacked: isTall,
                  pool: pool,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What goes on and what can be done, in the column beside the table.
class const _RailActions({
  required final TableActive active,
  required final CardCatalog catalog,
  required final TableStatus status,
  required final ValueChanged<String> onPlay,
  required final bool isRoomy,
  required final bool hasCardButtons,
  required final bool isTall,
  final int Function()? nowMs,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final (background, foreground) = status.tone.colorsIn(context);
    final small = texts.small.copyWith(color: foreground);
    final name = texts.name.copyWith(color: foreground);
    double lineOf(TextStyle style) =>
        MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    // As high as with a second line, so that the panel does not shrink while a
    // card is chosen.
    final isAlone =
        status.turn == null &&
        status.count == null &&
        status.note == null &&
        status.buttons.isEmpty;
    final count = switch (status.count) {
      final count? => Text(
        count,
        key: const ValueKey('corsair_target_count'),
        textAlign: .center,
        style: name,
      ),
      null => null,
    };
    final note = switch (status.note) {
      final note? => EffectText(
        note,
        words: catalog.words,
        key: const ValueKey('corsair_status_note'),
        textAlign: .center,
        style: small,
      ),
      null => null,
    };
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 6,
      children: [
        if (active.projectedState.pendingTriggers.isNotEmpty)
          PendingTriggerQueueTray(
            active: active,
            catalog: catalog,
            compact: true,
          ),
        // What only shows at times is above the panel, whose lower edge and main
        // button then stay where they are.
        if (isRoomy)
          SelectionActions(
            active: active,
            catalog: catalog,
            onPlay: onPlay,
            hasCardButtons: hasCardButtons,
          ),
        WaitingRing(
          isOn: status.isWaiting,
          color: status.tone.ringIn(context),
          corners: .circular(12),
          child: Container(
            key: status.key,
            padding: EdgeInsets.all(isRoomy ? 12 : 8),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 6,
              children: [
                if (status.turn case final turn?
                    when isRoomy || status.powers == null)
                  Text(turn, textAlign: .center, style: small),
                if (tableClocks(
                      active,
                      nowMs,
                      style: texts.name.copyWith(color: foreground),
                    )
                    case final clock?)
                  Center(
                    child: FittedBox(fit: .scaleDown, child: clock),
                  ),
                if (status.powers case final sides?)
                  BattlePowers(
                    sides: sides,
                    label: status.title,
                    style: (isRoomy ? texts.title : texts.name).copyWith(
                      fontFamily: texts.name.fontFamily,
                      fontWeight: .w700,
                      color: foreground,
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: isAlone ? lineOf(small) + 6 + lineOf(name) : 0,
                    ),
                    child: Center(
                      heightFactor: 1,
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          status.title,
                          key: const ValueKey('corsair_prompt_step_title'),
                          textAlign: .center,
                          style: name,
                        ),
                      ),
                    ),
                  ),
                // Side by side where there is little height for them.
                if (!isRoomy && count != null && note != null)
                  Wrap(
                    alignment: .center,
                    crossAxisAlignment: .center,
                    spacing: 6,
                    children: [count, note],
                  )
                else ...[
                  ?count,
                  ?note,
                ],
                if (status.badges.isNotEmpty)
                  Wrap(
                    alignment: .center,
                    spacing: 6,
                    runSpacing: 6,
                    children: status.badges,
                  ),
                if (isTall &&
                    status.buttons.isNotEmpty &&
                    status.buttons.first is! EnergyChoice)
                  ...status.buttons
                else if (status.buttons.isNotEmpty)
                  Wrap(
                    alignment: .center,
                    spacing: 6,
                    runSpacing: 6,
                    children: status.buttons,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
