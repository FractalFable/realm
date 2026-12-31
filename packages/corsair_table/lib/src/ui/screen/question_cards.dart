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
import '../ability_labels.dart';
import '../card_picker.dart';
import '../card_preview.dart';
import '../card_tile.dart';
import '../table_dialogs.dart';
import 'match_questions.dart';

class PendingTriggerQueueTray extends StatelessWidget {
  const PendingTriggerQueueTray({
    required this.active,
    required this.catalog,
    required this.compact,
    this.isNarrow = false,
    super.key,
  });

  final TableActive active;
  final CardCatalog catalog;
  final bool compact;

  /// Whether each trigger has more lines, because they are short.
  final bool isNarrow;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final triggers = active.projectedState.pendingTriggers;
    final labelSmall = context.texts.tiny;

    return Semantics(
      identifier: 'corsair_trigger_queue',
      container: true,
      child: DecoratedBox(
        key: const ValueKey('corsair_trigger_queue'),
        decoration: BoxDecoration(
          color: colors.leafSoft.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colors.line),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 12,
            vertical: compact ? 6 : 8,
          ),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: .center,
            children: [
              Row(
                mainAxisSize: .min,
                spacing: 4,
                children: [
                  Icon(
                    RealmIcons.lightning,
                    size: 16,
                    color: colors.onLeafSoft,
                  ),
                  Flexible(
                    child: Text(
                      '${catalog.words.triggers} (${triggers.length})',
                      key: const ValueKey('corsair_trigger_queue_count'),
                      style: context.texts.small.copyWith(
                        color: colors.onLeafSoft,
                        fontWeight: .w700,
                      ),
                    ),
                  ),
                ],
              ),
              for (var i = 0; i < triggers.length; i++)
                Builder(
                  builder: (_) {
                    final t = triggers[i];
                    final hidden =
                        t.abilityId == 'hidden' || t.sourceCardId == null;
                    final fg = hidden ? colors.inkSoft : colors.ink;
                    final text = hidden
                        ? 'Hidden ${catalog.words.trigger.toLowerCase()}'
                        : '${catalog[t.sourceCardId!]?.nameWithId ?? t.sourceCardId!} · ${abilityTriggerLabel(t.trigger, catalog.words)}';
                    return DecoratedBox(
                      key: ValueKey('corsair_trigger_chip_$i'),
                      decoration: BoxDecoration(
                        color: hidden ? colors.sunken : colors.ground,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: hidden ? colors.lineStrong : colors.line,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        child: isNarrow
                            ? Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text:
                                          '#${i + 1} ${active.handleOf(t.controller)} ',
                                      style: TextStyle(color: colors.inkSoft),
                                    ),
                                    TextSpan(text: text),
                                  ],
                                ),
                                maxLines: 4,
                                overflow: .ellipsis,
                                style: labelSmall.copyWith(
                                  color: fg,
                                  fontWeight: .w600,
                                ),
                              )
                            : Row(
                                mainAxisSize: .min,
                                spacing: 4,
                                children: [
                                  Text(
                                    '#${i + 1}',
                                    style: labelSmall.copyWith(
                                      color: colors.brand,
                                      fontWeight: .w700,
                                    ),
                                  ),
                                  Flexible(
                                    child: Text(
                                      active.handleOf(t.controller),
                                      maxLines: 1,
                                      overflow: .ellipsis,
                                      style: labelSmall.copyWith(
                                        color: colors.inkSoft,
                                      ),
                                    ),
                                  ),
                                  if (hidden)
                                    Icon(
                                      RealmIcons.eyeSlash,
                                      size: 12,
                                      color: fg,
                                    ),
                                  Flexible(
                                    child: Text(
                                      text,
                                      maxLines: 1,
                                      overflow: .ellipsis,
                                      style: labelSmall.copyWith(
                                        color: fg,
                                        fontWeight: hidden ? .w500 : .w600,
                                        fontStyle: hidden ? .italic : .normal,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small picture of a card that asks something. It gets large below the mouse,
/// and a tap opens it.
class const QuestionCard({
  required final CardDefinition card,
  required final GameWords words,
  required final double width,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => PreviewOnHover(
    card: PreviewedCard(definition: card, words: words),
    child: RealmPressable(
      key: const ValueKey('corsair_question_card'),
      onPressed: () =>
          showCardInspectorDialog(context, definition: card, words: words),
      child: Semantics(
        label: 'Inspect ${card.nameWithId}',
        // Its parts are made for a larger one.
        child: SizedBox(
          width: width,
          height: BoardCardTile.heightFor(width),
          child: FittedBox(
            child: LargeCard(
              definition: card,
              words: words,
              width: math.max(width, 92),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A card that asks something, with the answers, on the lower edge of the table.
/// Where there is room for it between the boards or in a column, that asks.
class const CardQuestionPanel({
  required final String title,
  required final CardDefinition card,
  required final GameWords words,

  /// Whether this is about its trigger, and not about the rest of its text.
  required final bool isTrigger,
  required final String? note,
  required final List<Widget> actions,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // On a phone on its side, more of the table is to be seen.
    builder: (context, room) => _panel(context, room.maxHeight < 500 ? 66 : 92),
  );

  Widget _panel(BuildContext context, double cardWidth) => CardPanel(
    title: title,
    note: note,
    actions: actions,
    isLow: true,
    child: Row(
      mainAxisAlignment: .center,
      spacing: 12,
      children: [
        QuestionCard(card: card, words: words, width: cardWidth),
        // A Life card is news, and only its trigger counts. The player knows
        // the others.
        if (isTrigger)
          Expanded(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: BoardCardTile.heightFor(cardWidth),
              ),
              child: SingleChildScrollView(
                // In the colors of the panel.
                child: Builder(
                  builder: (context) => TriggerText(
                    card.triggerText,
                    words: words,
                    style: context.texts.body,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class const SkipTargetsButton({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'corsair_skip_targets',
    child: InkButton(
      key: const ValueKey('corsair_skip_targets'),
      kind: .no,
      onPressed: () => unawaited(
        context.read<TableCubit>().submitAction(
          SelectTargetsAction(targetInstanceIds: const []),
        ),
      ),
      child: const Text('Skip'),
    ),
  );
}

/// A button that uses [ability] of [card], for where the card has none on it.
Widget activateButton(
  BuildContext context,
  TableActive active,
  CardCatalog catalog,
  CardInstance card,
  CardAbility ability,
) {
  final id = 'corsair_board_activate_${ability.id}';
  final canUse = usableAbilities(active, catalog, card).contains(ability);
  return Semantics(
    identifier: id,
    child: RealmButton.soft(
      key: ValueKey(id),
      onPressed: canUse
          ? () => unawaited(
              context.read<TableCubit>().activateAbility(
                card.instanceId,
                ability.id,
              ),
            )
          : null,
      child: Text(
        activateMainLabel(
          ability,
          card: catalog.require(card.cardId),
          words: catalog.words,
          alreadyUsed:
              ability.oncePerTurn &&
              card.usedOncePerTurnAbilityIds.contains(ability.id),
        ),
      ),
    ),
  );
}
