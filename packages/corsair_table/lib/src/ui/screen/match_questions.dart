import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../cubit/table_state.dart';
import '../card_buttons.dart';
import '../card_picker.dart';

TableLegalHints hintsOf(TableActive active, CardCatalog catalog) =>
    active.legalHints ??
    TableLegalHints.fromProjectedState(active.projectedState, catalog);

/// What the button that ends the phase of the viewer's turn says.
String endLabelOf(TableActive active, CardCatalog catalog) {
  final turn = catalog.rules.turn;
  final phase = active.isViewerMainPhase
      ? active.projectedState.turnPhase(catalog.rules)
      : null;
  return phase == null || turn.isLastToAct(phase)
      ? 'End Turn'
      : 'End ${phase.name}';
}

/// What the viewer is asked at the moment, if they can answer.
PendingPrompt? askedOf(TableActive active) =>
    switch (active.projectedState.pendingPrompt) {
      VisiblePrompt(:final prompt)
          when active.isInteractive &&
              prompt.player == active.projectedState.viewer.seat =>
        prompt,
      _ => null,
    };

/// The question where a Character goes that an effect has just played.
ChooseOptionPrompt? placedIn(TableActive active) => switch (askedOf(active)) {
  final ChooseOptionPrompt prompt when prompt.spots != null => prompt,
  _ => null,
};

/// The question that is answered by tapping cards on the table or in the hand.
SelectTargetsPrompt? tappedOn(TableActive active) => switch (askedOf(active)) {
  final SelectTargetsPrompt prompt
      when areOnTable(active, prompt.candidateInstanceIds) =>
    prompt,
  _ => null,
};

/// Whether [candidates] can be tapped where they are: in play, or in the hand
/// of the viewer. Otherwise the player gets to see them on a [CardPicker].
bool areOnTable(TableActive active, List<String> candidates) {
  final hand = active.bottomBoard.visibleHand ?? const <CardInstance>[];
  return candidates.every(
    (id) =>
        id == ReturnEnergyEffect.active ||
        id == ReturnEnergyEffect.rested ||
        active.projectedState.findInPlay(id) != null ||
        hand.any((card) => card.instanceId == id),
  );
}

/// Whether the viewer sits at the table and it is not a recording.
bool isSeated(TableActive active) =>
    active.mode != .replay && active.projectedState.viewer.seat != null;

/// The card [instanceId] in play, in a trash, or in the hand of the viewer.
CardInstance? cardOfPrompt(ProjectedGameState state, String instanceId) =>
    state.findInPlay(instanceId)?.$2 ??
    [
      for (final board in [state.p1, state.p2]) ...[
        ...?board.visibleHand,
        ...board.trash,
        for (final slot in board.life)
          if (slot.cardId case final cardId?)
            CardInstance(instanceId: slot.instanceId, cardId: cardId),
      ],
    ].where((c) => c.instanceId == instanceId).firstOrNull;

/// Whether the card [instanceId] is one of the deck of [seat]. The engine names
/// cards after their seat, so this works for a card that nobody can see too.
bool isAbilityOf(PlayerSeat seat, String instanceId) =>
    instanceId.startsWith('${seat.name}_');

/// The abilities of [card], one of the viewer's in play, that can be used now.
List<CardAbility> usableAbilities(
  TableActive active,
  CardCatalog catalog,
  CardInstance card,
) => [
  if (active.allows(.activate, catalog))
    for (final ability
        in catalog.require(card.cardId).abilitiesFor(.activateMain))
      if (GameEngine(catalog)
          .canActivate(active.projectedState, active.bottomSeat, card, ability))
        ability,
];

/// The card that a question is about, if it is not simply the one that asks:
/// what an effect moves, gives something to, or saves.
String? aboutOf(TableActive active) => switch (askedOf(active)) {
  ChooseOptionPrompt(:final targetId) => targetId,
  ConfirmAbilityPrompt(:final trigger) => trigger.saves,
  _ => null,
};

/// The cards in play that have the answers to a question on them, or none if
/// they do not all fit there.
Set<String> answersOnCard(
  TableActive active,
  CardButtonsRoom room,
  CardCatalog catalog,
) {
  final labels = switch (askedOf(active)) {
    final ConfirmAbilityPrompt asked => {
      for (final trigger in asked.all)
        trigger.sourceInstanceId: [
          for (final (_, label) in offersOnCard(
            asked,
            trigger.sourceInstanceId,
            catalog,
          ))
            label,
        ],
    },
    ChooseOptionPrompt(
      :final sourceInstanceId,
      :final targetId,
      :final labels,
      spots: null,
    ) =>
      {targetId ?? sourceInstanceId: labels},
    _ => const <String, List<String>>{},
  };
  return labels.entries.every(
        (card) =>
            active.projectedState.findInPlay(card.key) != null &&
            room.fits(card.value),
      )
      ? labels.keys.toSet()
      : const {};
}

/// Leaves it to the match where a Character goes that an effect plays.
const keepSpot = 'Pick for Me';

/// The answer for that: where the match has it comes last.
ChooseOptionAction keptSpot(ChooseOptionPrompt placed) => ChooseOptionAction(
  placed.labels.length - 1,
  spot: placed.spots?.lastOrNull,
);

const whichFirst = 'Which ability goes first?';

/// The abilities of the card [id] that [asked] offers, by their place in it, with
/// what their buttons say.
List<(int, String)> offersOnCard(
  ConfirmAbilityPrompt asked,
  String id,
  CardCatalog catalog,
) {
  final here = [
    for (final (index, trigger) in asked.all.indexed)
      if (trigger.sourceInstanceId == id) (index, trigger),
  ];
  final isSame =
      here.map((offer) => offer.$2.trigger).toSet().length < here.length;
  return [
    for (final (place, (index, trigger)) in here.indexed)
      (
        index,
        here.length == 1
            ? 'Activate'
            : '${abilityTriggerLabel(trigger.trigger, catalog.words, of: catalog[trigger.sourceCardId]?.type)}'
                  '${isSame ? ' ${place + 1}' : ''}',
      ),
  ];
}

/// What tells [trigger] from the others of [all] that look the same.
String whichOf(
  TableActive active,
  List<PendingTrigger> all,
  PendingTrigger trigger,
  CardCatalog catalog,
) {
  final label = abilityTriggerLabel(
    trigger.trigger,
    catalog.words,
    of: catalog[trigger.sourceCardId]?.type,
  );
  final same = [
    for (final t in all)
      if (t.sourceCardId == trigger.sourceCardId) t,
  ];
  if (same.length == 1) return label;
  final place = active.projectedState
      .boardOf(trigger.controller)
      .characters
      .indexWhere((card) => card.instanceId == trigger.sourceInstanceId);
  final isTwice = same.any(
    (t) =>
        !identical(t, trigger) &&
        t.sourceInstanceId == trigger.sourceInstanceId,
  );
  return place < 0 || isTwice
      ? '$label · ${same.indexOf(trigger) + 1} of ${same.length}'
      : '$label · Place ${place + 1} on the table';
}

/// What an ability with [trigger] is called on a card of the type [of]. Cards
/// print Main for what an Event does when it is played.
String abilityTriggerLabel(
  AbilityTrigger trigger,
  GameWords words, {
  required CardType? of,
}) => switch (trigger) {
  .onPlay when of == .event => 'Main',
  .onPlay => 'On Play',
  .whenAttacking => 'When Attacking',
  .onBlock => 'On Block',
  .onKO => 'On ${words.knockedOut}',
  .activateMain => 'Activate Main',
  .counter => words.counter,
  .lifeTrigger => '${words.life} ${words.trigger}',
  .endOfTurn => 'End of Turn',
  .yourTurnAura => 'Start of Turn',
  .continuous => 'Always',
  .onOpponentAttack => "On Opponent's Attack",
  .onAttacked => 'When Attacked',
  .endOfOpponentTurn => "End of Opponent's Turn",
  .onRested => 'When Rested',
  .onAttackDamage => 'On Damage',
  .onBattleKo || .onCharacterKo => 'After a ${words.knockedOut}',
  .onBattle => 'In Battle',
  .onBattleEnd => 'After Battle',
  .onCharacterLeft => '${words.character} Gone',
  .onCharacterPlayed => '${words.character} Played',
  .onEventPlayed => '${words.event} Used',
  .onLifeLost => '${words.life} Lost',
  .onBlockerUsed => '${words.keyword(.blocker)} Used',
  .onLifeTriggerUsed => '${words.trigger} Used',
  .onEnergyReturned => '${words.energy} Returned',
  .onHandTrashed => 'Hand to ${words.trash}',
  .onDraw => 'After Drawing',
  .onEnergyAttached => '${words.energy} Attached',
  .onGameStart => 'Start of the Match',
  .onDamage => 'After Damage',
  .insteadOfKo ||
  .insteadOfLeaving ||
  .insteadOfRest ||
  .insteadOfDamage => 'Instead',
};

/// How large the pool is in a column beside the table that is high enough.
const energyPoolSize = Size(132, 88);

/// What an option means that the engine calls [label]. Its ways to do nothing
/// are No, None, and none of a number, such as 'No Energy'.
InkButtonKind kindOfOption(String label) =>
    label == 'No' || label == 'None' || label.startsWith('No ') ? .no : .go;
