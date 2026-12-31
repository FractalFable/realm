import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../../cubit/table_cubit.dart';
import '../../cubit/table_state.dart';
import '../card_picker.dart';
import '../card_preview.dart';
import '../card_sort.dart';
import '../card_tile.dart';
import '../hand_row.dart';
import '../table_dialogs.dart';
import '../table_effects.dart';
import '../table_zones.dart';
import 'match_questions.dart';
import 'question_cards.dart';

/// The cards of the hand, all of them in sight.
class const HandCards({
  required final TableActive active,

  /// How the player looks at it. The match does not know.
  required final CardSort sort,
  required final CardCatalog catalog,
  required final TableMetrics metrics,

  /// The cards that are chosen for what the match asks.
  required final List<String> chosen,

  /// The card for which a Character has to make room.
  required final String? waiting,

  /// The one card that is chosen for what the match asks, but not confirmed.
  required final String? unconfirmed,

  /// The cards that the coach has an idea about.
  required final Set<String> ideaCards,

  /// The card that the player drags.
  required final TableDrag drag,
  required final VoidCallback onDragStart,

  /// The player lets go of a card that was dragged.
  required final ValueChanged<String> onDrop,
  required final ValueChanged<String> onPlay,

  /// The same for a card that was not chosen before.
  required final ValueChanged<String> onPlayAtOnce,
  required final ValueChanged<String> onPick,
  super.key,
}) extends StatelessWidget {
  bool _isUp(CardInstance card) =>
      active.selectedHandInstanceId == card.instanceId ||
      aboutOf(active) == card.instanceId ||
      waiting == card.instanceId ||
      unconfirmed == card.instanceId ||
      chosen.contains(card.instanceId);

  @override
  Widget build(BuildContext context) {
    final projected = active.projectedState;
    final hand = sort.apply(
      active.bottomBoard.visibleHand!,
      catalog,
      costOf: (card) => catalog.require(card.cardId).cost == null
          ? null
          : projected.playCost(active.bottomSeat, card, catalog),
      counterOf: (card) => projected.counterOf(card, catalog),
    );
    final about = aboutOf(active);
    if (hand.isEmpty) {
      return SizedBox(
        key: const ValueKey('corsair_hand_sheet'),
        height: metrics.handCardHeight + 8,
        child: Center(child: Text('Hand is empty', style: context.texts.small)),
      );
    }
    final cards = {for (final card in hand) card.instanceId: card};
    // While cards are there to be tapped, a finger only looks for one.
    final isPicking = active.isInteractive && tappedOn(active) != null;
    return SizedBox(
      key: const ValueKey('corsair_hand_sheet'),
      height: metrics.handCardHeight + 8,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: HandRow(
          ids: [...cards.keys],
          cardWidth: metrics.handCardWidth,
          open: about ?? active.selectedHandInstanceId ?? waiting,
          isUp: (id) => _isUp(cards[id]!),
          // Nothing covers the card that a question is about.
          front: about,
          isCarrying: drag.play != null,
          staysOpen: isPicking,
          onSlide: (id) {
            if (isPicking || active.selectedHandInstanceId == id) return;
            context.read<TableCubit>().selectHandCard(id);
          },
          cardBuilder: (id) => _handCard(context, cards[id]!),
        ),
      ),
    );
  }

  /// The places on the player's board that a Character can go to.
  Set<int> get _freeSpots {
    final board = active.bottomBoard;
    final allowed = catalog.rules.maxCharacters;
    if (board.characters.length >= allowed) return const {};
    final places = TableMetrics.placesOn(board, allowed: allowed);
    return {
      for (var i = 0; i < places; i++)
        if (board.characterOn(i) == null) i,
    };
  }

  Widget _handCard(BuildContext context, CardInstance card) {
    final cubit = context.read<TableCubit>();
    final projected = active.projectedState;
    final words = catalog.words;
    final def = catalog.require(card.cardId);
    final cost = projected.playCost(active.bottomSeat, card, catalog);
    final hints = hintsOf(active, catalog);
    final canPlay =
        active.allows(.play, catalog) &&
        hints.playableHandIds.contains(card.instanceId);
    final canCounter =
        active.isViewerDefending &&
        projected.battle?.step == .counter &&
        hints.counterHandIds.contains(card.instanceId);
    final asked = askedOf(active);
    final isAsked =
        tappedOn(active)?.candidateInstanceIds.contains(card.instanceId) ??
        false;
    final isChoosing =
        asked is SelectTargetsPrompt ||
        active.isViewerDefending && projected.battle?.step == .counter;
    final isSelected = active.selectedHandInstanceId == card.instanceId;
    final canUse = canPlay || canCounter;
    final isOneTap =
        LookScope.of(context).isOneTap(canCounter ? .counter : .play) &&
        // Whoever gives Energy only missed the card for it.
        !active.attachingEnergy;
    // Also while the player's own attack goes on, so that the hand does not
    // light up and go dark again with each one.
    final isTurnToPlay =
        active.isPlaying &&
        projected.phase == .main &&
        projected.activePlayer == active.bottomSeat &&
        (projected
                .turnPhase(catalog.rules)
                ?.actions
                .contains(RulesAction.play) ??
            false) &&
        !isAsked &&
        !isChoosing;
    final lacksEnergy = isTurnToPlay && cost > active.bottomBoard.activeEnergy;
    final tile = PreviewOnHover(
      card: PreviewedCard(definition: def, words: words, cost: cost),
      child: EffectAnchor(
        place: .card(card.instanceId),
        child: BoardCardTile(
          key: ValueKey('corsair_hand_${card.instanceId}'),
          definition: def,
          words: words,
          instance: card,
          effectiveCost: cost,
          counter: projected.counterOf(card, catalog),
          width: metrics.handCardWidth,
          cue: isAsked
              ? .target
              : canCounter
              ? .counter
              : .play,
          selected: _isUp(card),
          isAbout: aboutOf(active) == card.instanceId,
          place: placeAmong(chosen, card.instanceId),
          highlighted: isAsked || canCounter || canPlay,
          faded: !isAsked && !canCounter && isChoosing,
          dimmed:
              lacksEnergy ||
              isTurnToPlay && active.isViewerMainPhase && !canPlay,
          lacksEnergy: lacksEnergy,
          isIdea: ideaCards.contains(card.instanceId),
          isUsedAtOnce: isOneTap,
          onTap: !active.isInteractive
              ? null
              : isAsked
              ? () => onPick(card.instanceId)
              : canUse && isOneTap
              ? () => onPlayAtOnce(card.instanceId)
              // The second tap on a card uses it.
              : isSelected && canUse
              ? () => onPlay(card.instanceId)
              : () => cubit.selectHandCard(card.instanceId),
          onInspect: () => unawaited(
            showCardInspectorDialog(
              context,
              definition: def,
              words: words,
              instance: card,
              effectiveCost: cost,
            ),
          ),
        ),
      ),
    );
    if (!canPlay) return tile;
    return DragSource(
      drag: drag,
      isUpright: true,
      onStart: onDragStart,
      pick: (grip, {required isTouch}) => HeldCard(
        id: card.instanceId,
        spots: def.type == .character ? _freeSpots : const {},
        grip: grip,
        isTouch: isTouch,
        widthInPlay: metrics.cardWidth,
        picture: BoardCardTile(
          definition: def,
          words: words,
          instance: card,
          effectiveCost: cost,
          counter: projected.counterOf(card, catalog),
          width: metrics.handCardWidth,
        ),
      ),
      onEnd: () => onDrop(card.instanceId),
      child: Opacity(
        opacity: drag.held?.id == card.instanceId ? 0.25 : 1,
        child: tile,
      ),
    );
  }
}

/// On a phone: a chosen card of the hand, large enough to read, or only the
/// buttons for a chosen card on the board.
class const SelectionTray({
  required final TableActive active,
  required final CardCatalog catalog,
  required final ValueChanged<String> onPlay,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final actions = SelectionActions(
      active: active,
      catalog: catalog,
      onPlay: onPlay,
      isTight: true,
    );
    final inHand = actions.handCard;
    if (inHand != null) {
      return CardPreview(
        key: const ValueKey('corsair_selection_tray'),
        card: PreviewedCard(
          definition: catalog.require(inHand.cardId),
          words: catalog.words,
          cost: active.projectedState.playCost(
            active.bottomSeat,
            inHand,
            catalog,
          ),
        ),
        artWidth: 112,
        wide: true,
        actions: actions,
      );
    }
    if (actions.boardCard == null) return const SizedBox.shrink();
    return Align(
      alignment: .bottomRight,
      widthFactor: 1,
      child: DecoratedBox(
        key: const ValueKey('corsair_selection_tray'),
        decoration: BoxDecoration(
          color: context.colors.raised,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.colors.lineStrong),
        ),
        child: Padding(padding: const EdgeInsets.all(8), child: actions),
      ),
    );
  }
}

/// What can be done with the chosen card.
class const SelectionActions({
  required final TableActive active,
  required final CardCatalog catalog,

  /// Plays a card of the hand.
  required final ValueChanged<String> onPlay,

  /// Whether there is only room for the buttons that nothing else replaces.
  final bool isTight = false,

  /// Whether the abilities that can be used now are on the card itself. The
  /// others stay here, turned off, so that they do not cover the card for
  /// nothing.
  final bool hasCardButtons = false,
  super.key,
}) extends StatelessWidget {
  CardInstance? get handCard =>
      _findSelectedHand(active.bottomBoard.visibleHand);

  CardInstance? get boardCard => _findSelectedBoardCard();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TableCubit>();
    final projected = active.projectedState;
    final words = catalog.words;
    final selectedHandCard = handCard;
    final selectedHandDef = selectedHandCard == null
        ? null
        : catalog.require(selectedHandCard.cardId);
    final selectedHandCounter = selectedHandCard == null
        ? 0
        : projected.counterOf(selectedHandCard, catalog);
    final isCounterWindow =
        active.isViewerDefending && projected.battle?.step == .counter;
    final selectedBoardCard = boardCard;
    final selectedBoardDef = selectedBoardCard == null
        ? null
        : catalog.require(selectedBoardCard.cardId);
    final selectedBoardAbilities = selectedBoardDef == null
        ? const <CardAbility>[]
        : selectedBoardDef.abilitiesFor(.activateMain);
    final usable = selectedBoardCard == null
        ? const <CardAbility>[]
        : usableAbilities(active, catalog, selectedBoardCard);
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      alignment: .end,
      children: [
        if (selectedHandCard != null && selectedHandDef != null)
          if (isCounterWindow)
            Semantics(
              identifier: 'corsair_play_counter',
              child: RealmButton.soft(
                key: const ValueKey('corsair_play_counter'),
                onPressed: () => onPlay(selectedHandCard.instanceId),
                child: Text(
                  selectedHandCounter > 0
                      ? '${words.counter} (+$selectedHandCounter)'
                      : 'Play ${words.counter} ${words.event}',
                ),
              ),
            )
          else if (active.allows(.play, catalog))
            Semantics(
              identifier: 'corsair_play_card',
              child: RealmButton.soft(
                key: const ValueKey('corsair_play_card'),
                onPressed: () => onPlay(selectedHandCard.instanceId),
                child: Text(
                  'Play (${projected.playCost(active.bottomSeat, selectedHandCard, catalog)})',
                ),
              ),
            ),
        if (selectedHandCard != null && selectedHandDef != null)
          RealmButton.outline(
            key: const ValueKey('corsair_inspect_card'),
            onPressed: () => unawaited(
              showCardInspectorDialog(
                context,
                definition: selectedHandDef,
                words: words,
                instance: selectedHandCard,
                effectiveCost: projected.playCost(
                  active.bottomSeat,
                  selectedHandCard,
                  catalog,
                ),
              ),
            ),
            child: const Text('Inspect'),
          ),
        if (selectedBoardCard != null && selectedBoardDef != null) ...[
          if (active.allows(.activate, catalog))
            for (final ability in selectedBoardAbilities)
              if (!hasCardButtons || !usable.contains(ability))
                activateButton(
                  context,
                  active,
                  catalog,
                  selectedBoardCard,
                  ability,
                ),
          Semantics(
            identifier: 'corsair_inspect_board_card',
            child: RealmButton.outline(
              key: const ValueKey('corsair_inspect_board_card'),
              onPressed: () {
                final boardPower = projected.effectivePower(
                  active.bottomSeat,
                  selectedBoardCard,
                  catalog,
                );
                final boardCost = selectedBoardDef.cost == null
                    ? null
                    : projected.effectiveCost(selectedBoardCard, catalog);
                final boardGranted = projected.grantedKeywords(
                  selectedBoardCard,
                  catalog,
                );
                final canActivate = usable.isNotEmpty;
                unawaited(
                  showCardInspectorDialog(
                    context,
                    definition: selectedBoardDef,
                    words: words,
                    instance: selectedBoardCard,
                    effectivePower: boardPower,
                    effectiveCost: boardCost,
                    grantedKeywords: boardGranted,
                    canActivateAbilities: canActivate,
                    onActivateAbility: canActivate
                        ? (abilityId) => unawaited(
                            cubit.activateAbility(
                              selectedBoardCard.instanceId,
                              abilityId,
                            ),
                          )
                        : null,
                  ),
                );
              },
              child: const Text('Inspect'),
            ),
          ),
        ],
        // Another tap lets go of a card on the board, but uses one of the hand.
        if (selectedHandCard != null || selectedBoardCard != null && !isTight)
          Semantics(
            identifier: 'corsair_unselect',
            child: RealmButton.outline(
              key: const ValueKey('corsair_unselect'),
              onPressed: cubit.clearSelection,
              child: const Text('Unselect'),
            ),
          ),
      ],
    );
  }

  CardInstance? _findSelectedHand(List<CardInstance>? hand) {
    final selectedId = active.selectedHandInstanceId;
    if (hand == null || selectedId == null) {
      return null;
    }
    for (final card in hand) {
      if (card.instanceId == selectedId) {
        return card;
      }
    }
    return null;
  }

  CardInstance? _findSelectedBoardCard() {
    final selectedId = active.selectedAttackerInstanceId;
    if (selectedId == null) {
      return null;
    }
    final found = active.projectedState.findInPlay(selectedId);
    if (found == null || found.$1 != active.bottomSeat) {
      return null;
    }
    return found.$2;
  }
}
