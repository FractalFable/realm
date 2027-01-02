import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../../cubit/table_cubit.dart';
import '../../cubit/table_state.dart';
import '../ability_labels.dart';
import '../checkpoint_dialog.dart';
import '../label_marks.dart';
import '../match_end_dialog.dart';
import '../pile_places.dart';
import '../table_zones.dart';
import 'match_questions.dart';
import 'question_cards.dart';
import 'table_messages.dart';

/// What goes on, and what the viewer can do about it. The column beside the
/// table and the bar of a phone show the same.
@immutable
class const TableStatus({
  required final String title,
  final Key? key,

  /// How many of how many cards are chosen.
  final String? count,

  /// Why something is not possible, or what a card says.
  final String? note,

  /// The card that asks, where nothing else on the page shows it.
  final CardDefinition? card,

  /// The colors of the card that the [title] asks about.
  final Set<CardColor>? colors,

  /// Turn and phase, where the title does not say enough.
  final String? turn,

  /// The numbers of a battle, instead of the title.
  final BattleSides? powers,
  final List<Widget> badges = const [],
  final List<Widget> buttons = const [],
  final StatusTone tone = .quiet,

  /// Whether the answers are here, and not on a panel over the table or a card.
  final bool isAnsweredHere = true,
}) {
  /// Whether the match goes on only when the viewer does something here.
  bool get isWaiting => switch (tone) {
    .asked => isAnsweredHere,
    .battle || .safe => buttons.isNotEmpty,
    .quiet || .own || .over => false,
  };
}

enum StatusTone {
  quiet,
  own,
  asked,
  battle,

  /// A battle that the viewer does not lose as it stands.
  safe,
  over;

  /// The border of what waits for the viewer.
  Color ringIn(BuildContext context) => switch (this) {
    .battle => attackColor,
    .safe => context.colors.leaf,
    .quiet || .own || .asked || .over => context.colors.ember,
  };

  (Color background, Color foreground) colorsIn(BuildContext context) {
    final colors = context.colors;
    return switch (this) {
      .quiet => (colors.sunken, colors.ink),
      .own || .over => (colors.brandSoft, colors.onBrandSoft),
      .asked => (colors.emberSoft, colors.onEmberSoft),
      .battle => (colors.dangerSoft, colors.onDangerSoft),
      .safe => (colors.leafSoft, colors.onLeafSoft),
    };
  }
}

/// A button that sends [action].
Widget _actionButton(
  BuildContext context, {
  required String id,
  required String label,
  required GameAction action,
  InkButtonKind kind = .go,
}) {
  void send() => unawaited(context.read<TableCubit>().submitAction(action));
  return Semantics(
    identifier: id,
    child: InkButton(
      key: ValueKey(id),
      kind: kind,
      onPressed: send,
      child: Text(label),
    ),
  );
}

/// Says no to every ability that waits and does not have to happen.
Widget skipAllButton(BuildContext context) => _actionButton(
  context,
  id: 'corsair_skip_ability',
  label: 'Skip All',
  action: const ConfirmAbilityAction(use: false, all: true),
  kind: .no,
);

/// Puts the Energy in the hand of the player back into the pool.
Widget putBackButton(VoidCallback onPressed) => Semantics(
  identifier: 'corsair_put_back',
  child: InkButton(
    key: const ValueKey('corsair_put_back'),
    kind: .other,
    onPressed: onPressed,
    child: const Text('Put Back'),
  ),
);

/// Takes all Energy that is left in the pool.
Widget takeAllButton(VoidCallback? onPressed) => Semantics(
  identifier: 'corsair_take_all_energy',
  child: InkButton(
    key: const ValueKey('corsair_take_all_energy'),
    onPressed: onPressed,
    child: const Text('Take All'),
  ),
);

/// The match has just ended, and [MatchEndNotice] tells the rest.
const endingKey = ValueKey('corsair_match_ending');

/// What [active] is about right now. With [isOnPanel], a panel over the table has
/// the buttons that answer. With [isOnCard], the card itself has them, except for
/// the one that skips it.
TableStatus statusOf(
  BuildContext context, {
  required TableActive active,
  required CardCatalog catalog,
  required List<String> chosen,
  required VoidCallback onConfirm,

  /// Confirms the one card that is chosen, if there is one.
  required Widget? confirmButton,

  /// Chooses a token of Energy, and which one is chosen but not confirmed.
  required ValueChanged<String> onToken,
  required String? chosenToken,
  required VoidCallback? onCancelRoom,

  /// Leaves the table.
  required VoidCallback? onLeave,

  /// Whether the end of the match is still to be told by [MatchEndNotice].
  required bool isNews,

  /// Whether the card that gets Energy is chosen, and only the amount is not.
  required bool isGiving,

  /// Puts the Energy in the hand of the player back, if there is some.
  required VoidCallback? onPutBack,

  /// Takes the rest of the pool, if there is some.
  required VoidCallback? onTakeAll,
  required bool isOnPanel,
  required bool isOnCard,

  /// Whether this goes into the bar of a phone, which has room for two buttons.
  required bool isPhone,

  /// Whether what passes is on the round button, and not here.
  required bool hasRoundButton,
}) {
  final projected = active.projectedState;
  final words = catalog.words;
  final turn =
      'Turn ${projected.turnNumber} · ${phaseLabelOf(projected, catalog)}';
  if (projected.isGameOver) {
    // Who won, and the buttons for what comes next, would be there twice.
    if (isNews) return const TableStatus(key: endingKey, title: 'Match over');
    return _gameOverStatus(
      context,
      active,
      catalog,
      isPhone: isPhone,
      onLeave: onLeave,
    );
  }

  if (projected.pendingPrompt case final prompt?) {
    final asked = askedOf(active);
    if (asked == null) {
      return TableStatus(
        key: const ValueKey('corsair_waiting_prompt_banner'),
        title:
            'Waiting for '
            '${prompt.player == active.ownSeat ? 'you' : active.handleOf(prompt.player)}',
        turn: turn,
      );
    }
    final (title, buttons) = questionOf(
      context,
      active,
      catalog,
      asked,
      onToken: onToken,
      chosenToken: chosenToken,
    );
    const key = ValueKey('corsair_prompt_banner');
    if (isOnPanel || isOnCard) {
      return TableStatus(
        key: key,
        title: title,
        colors: _askingCard(active, catalog, asked)?.colors,
        tone: .asked,
        isAnsweredHere: false,
        buttons: [
          if (isOnCard &&
              asked is ConfirmAbilityPrompt &&
              asked.canRefuseAny &&
              !hasRoundButton)
            buttons.first,
        ],
      );
    }
    if (asked case SelectTargetsPrompt(
      :final minTargets,
      :final maxTargets,
      :final pendingEffect,
    )) {
      final together = togetherLabel(pendingEffect).trim();
      final notes = [
        // Where there is room for one only, it is what the player may choose.
        // The chosen cards say where they go, too.
        if (hasRoundButton || together.isEmpty) ?orderNote(asked),
        if (together.isNotEmpty) together,
      ];
      return TableStatus(
        key: key,
        title: title,
        // The title says whether it can be fewer.
        count: maxTargets > 1
            ? '${chosen.length} / ${mostTargets(asked)}'
            : null,
        note: notes.isEmpty ? null : notes.join(' · '),
        tone: .asked,
        buttons: [
          ...buttons,
          if (minTargets == 0 && !hasRoundButton) const SkipTargetsButton(),
          ?confirmButton,
          if (maxTargets > 1)
            Semantics(
              identifier: 'corsair_confirm_targets',
              child: InkButton(
                key: const ValueKey('corsair_confirm_targets'),
                onPressed: chosen.length >= minTargets && chosen.isNotEmpty
                    ? onConfirm
                    : null,
                child: const Text('Confirm'),
              ),
            ),
        ],
      );
    }
    return TableStatus(
      key: key,
      title: title,
      // The rest of the card can be long, and this is what counts.
      note: asked is LifeTriggerPrompt
          ? triggerTextOf(catalog.require(asked.lifeCard.cardId), words)
          : null,
      card: hasRoundButton ? _askingCard(active, catalog, asked) : null,
      colors: _askingCard(active, catalog, asked)?.colors,
      tone: .asked,
      buttons: hasRoundButton && placedIn(active) != null
          ? const []
          : hasRoundButton &&
                asked is ConfirmAbilityPrompt &&
                asked.canRefuseAny
          ? buttons.sublist(1)
          : buttons,
    );
  }

  if (onCancelRoom != null) {
    return TableStatus(
      key: const ValueKey('corsair_room_banner'),
      title: 'Which ${words.character} makes room?',
      tone: .asked,
      buttons: [
        Semantics(
          identifier: 'corsair_cancel_room',
          child: InkButton(
            key: const ValueKey('corsair_cancel_room'),
            kind: .no,
            onPressed: onCancelRoom,
            child: const Text('Cancel'),
          ),
        ),
        ?confirmButton,
      ],
    );
  }
  if (projected.battle case final battle?) {
    return _battleStatus(
      context,
      active,
      catalog,
      battle,
      turn,
      confirmButton: confirmButton,
      hasRoundButton: hasRoundButton,
    );
  }
  if (active.mode != .replay) {
    if (active.attachingEnergy) {
      return TableStatus(
        title: isGiving ? 'How many?' : 'Which card gets ${words.energy}?',
        tone: .asked,
        buttons: [
          // A finger has no other button, and little room beside the cards.
          if (onPutBack != null) ...[
            putBackButton(onPutBack),
            if (onTakeAll != null) takeAllButton(onTakeAll),
          ],
        ],
      );
    }
    if (active.selectedAttackerInstanceId case final id?) {
      if (projected.findInPlay(id) case (final owner, final card)) {
        return _selectedStatus(active, catalog, owner, card, confirmButton);
      }
    }
  }
  // Nobody who watches a bot is that bot.
  final mine =
      projected.viewer.seat == projected.activePlayer &&
      !context.read<TableCubit>().isWatchingBots;
  return TableStatus(
    key: const ValueKey('corsair_turn_status'),
    title: '${active.ownerOf(projected.activePlayer)} turn',
    turn: turn,
    tone: mine ? .own : .quiet,
    badges: [
      if (projected.nextTurnOf != null)
        Text(
          'Extra turn next',
          key: const ValueKey('corsair_extra_turn'),
          style: context.texts.tiny.copyWith(
            color: (mine ? StatusTone.own : StatusTone.quiet)
                .colorsIn(context)
                .$2,
            fontWeight: .w700,
          ),
        ),
    ],
  );
}

/// The card that [asked] names, or whose abilities it is about. `null` if those
/// are of several cards.
CardDefinition? _askingCard(
  TableActive active,
  CardCatalog catalog,
  PendingPrompt asked,
) => switch (asked) {
  ConfirmAbilityPrompt(:final trigger, :final others)
      when others.every(
        (other) => other.sourceInstanceId == trigger.sourceInstanceId,
      ) =>
    catalog.require(trigger.sourceCardId),
  ChooseOptionPrompt(:final sourceInstanceId, :final targetId) =>
    switch ((targetId == null
            ? null
            : cardOfPrompt(active.projectedState, targetId)) ??
        cardOfPrompt(active.projectedState, sourceInstanceId)) {
      final card? => catalog.require(card.cardId),
      null => null,
    },
  _ => null,
};

/// A question in a few words, and the buttons that answer it.
(String title, List<Widget> buttons) questionOf(
  BuildContext context,
  TableActive active,
  CardCatalog catalog,
  PendingPrompt prompt, {
  ValueChanged<String>? onToken,
  String? chosenToken,
}) {
  final words = catalog.words;
  switch (prompt) {
    case ChooseTurnOrderPrompt():
      return (
        active.ownSeat == null
            ? '${active.handleOf(prompt.player)} won the roll'
            : 'You won the roll',
        [
          _actionButton(
            context,
            id: 'corsair_go_second',
            label: 'Go Second',
            action: const ChooseTurnOrderAction(goFirst: false),
            kind: .other,
          ),
          _actionButton(
            context,
            id: 'corsair_go_first',
            label: 'Go First',
            action: const ChooseTurnOrderAction(goFirst: true),
          ),
        ],
      );
    case MulliganPrompt():
      // What a good hand is depends on it.
      final isFirst = active.projectedState.firstPlayer == prompt.player;
      return (
        '${active.ownSeat == null ? '${active.handleOf(prompt.player)} goes' : 'You go'} '
            '${isFirst ? 'first' : 'second'}',
        [
          _actionButton(
            context,
            id: 'corsair_mulligan',
            label: 'Mulligan',
            action: const MulliganAction(keepHand: false),
            kind: .other,
          ),
          _actionButton(
            context,
            id: 'corsair_keep_hand',
            label: 'Keep Hand',
            action: const MulliganAction(keepHand: true),
          ),
        ],
      );
    case ConfirmAbilityPrompt(others: [_, ...], :final canRefuseAny):
      // The cards have the rest of the answers, on the table or on a panel.
      return (whichFirst, [if (canRefuseAny) skipAllButton(context)]);
    case ConfirmAbilityPrompt(:final trigger):
      final card = catalog.require(trigger.sourceCardId).nameWithId;
      List<String> named(List<String> ids) => [
        for (final id in ids)
          if (active.projectedState.findInPlay(id) case (_, final card))
            catalog.require(card.cardId).nameWithId,
      ];
      final saved = named(
        GameEngine(catalog).stayingAfter(active.projectedState, trigger),
      );
      return (
        trigger.saves == null
            ? 'Use the ability of $card?'
            : saved.isEmpty &&
                  trigger.savesToo.isEmpty &&
                  trigger.saves == trigger.sourceInstanceId
            ? 'Let $card leave play by its own ability instead?'
            : saved.isEmpty
            ? 'Use the ability of $card to let '
                  '${_listed(named(trigger.allSaved))} leave play in another '
                  'way?'
            : switch (trigger.trigger) {
                .insteadOfDamage =>
                  'Use the ability of $card and take no damage?',
                .insteadOfRest =>
                  'Use the ability of $card to keep '
                      '${_listed(saved)} active?',
                _ =>
                  'Use the ability of $card to keep '
                      '${_listed(saved)} in play?',
              },
        [
          _actionButton(
            context,
            id: 'corsair_skip_ability',
            label: 'Skip',
            action: const ConfirmAbilityAction(use: false),
            kind: .no,
          ),
          _actionButton(
            context,
            id: 'corsair_use_ability',
            label: 'Activate',
            action: const ConfirmAbilityAction(use: true),
          ),
        ],
      );
    case ChooseOptionPrompt(:final targetId?, spots: _?):
      final card = cardOfPrompt(active.projectedState, targetId);
      return (
        card == null
            ? 'Choose a place'
            : 'Choose a place for ${catalog.require(card.cardId).nameWithId}',
        [
          _actionButton(
            context,
            id: 'corsair_keep_spot',
            label: keepSpot,
            action: keptSpot(prompt),
          ),
        ],
      );
    case ChooseOptionPrompt(
      :final labels,
      :final sourceInstanceId,
      :final howMany,
      :final targetId,
    ):
      final question = howMany ? 'How Many?' : 'Choose One';
      final view = active.projectedState;
      // Always by name too: a mark on it is of no use where a panel covers it.
      final card =
          (targetId == null ? null : cardOfPrompt(view, targetId)) ??
          cardOfPrompt(view, sourceInstanceId);
      return (
        card == null
            ? question
            : '${catalog.require(card.cardId).nameWithId}: $question',
        [
          for (final (index, label) in labels.indexed)
            _actionButton(
              context,
              id: 'corsair_option_$index',
              label: label,
              action: ChooseOptionAction(index),
              kind: kindOfOption(label),
            ),
        ],
      );
    case LifeTriggerPrompt():
      return (
        '${words.life} [${words.trigger}]',
        [
          _actionButton(
            context,
            id: 'corsair_add_to_hand',
            label: 'Add to Hand',
            action: const ResolveLifeTriggerAction(activateTrigger: false),
            kind: .other,
          ),
          _actionButton(
            context,
            id: 'corsair_activate_trigger',
            label: 'Activate [${words.trigger}]',
            action: const ResolveLifeTriggerAction(activateTrigger: true),
          ),
        ],
      );
    case SelectTargetsPrompt(:final candidateInstanceIds):
      return (
        targetTitle(prompt, words: words),
        [
          for (final id in const [
            ReturnEnergyEffect.active,
            ReturnEnergyEffect.rested,
          ])
            if (candidateInstanceIds.contains(id))
              EnergyChoice(
                id: id,
                label: words.energy,
                isChosen: id == chosenToken,
                onPressed: onToken == null ? null : () => onToken(id),
              ),
        ],
      );
    case ArrangeCardsPrompt() || SelectFromRevealedPrompt():
      return ('Your choice', const []);
  }
}

/// Energy that can be chosen, because it is no card. It looks like that of the
/// pool that the player has chosen in the settings.
class const EnergyChoice({
  required final String id,
  required final String label,
  required final bool isChosen,
  required final VoidCallback? onPressed,
  super.key,
}) extends StatelessWidget {
  static const _width = 56.0;
  static const _height = 48.0;
  static const _artSize = 34.0;

  @override
  Widget build(BuildContext context) {
    final isActive = id == ReturnEnergyEffect.active;
    final look = LookScope.of(context).energyGiving;
    final word = isActive ? 'Active' : 'Rested';
    return RealmPressable(
      key: ValueKey('corsair_target_$id'),
      corners: BorderRadius.circular(8),
      onPressed: onPressed,
      selected: isChosen,
      child: Semantics(
        identifier: 'corsair_target_$id',
        label: '$word $label',
        excludeSemantics: true,
        child: Container(
          width: _width,
          height: _height,
          foregroundDecoration: isChosen
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.colors.brand, width: 3),
                )
              : null,
          child: Column(
            children: [
              SizedBox(
                width: _width,
                height: _artSize,
                child: switch (look) {
                  // Its letters are what the player knows it by, and they are
                  // as empty as in the pool.
                  .boom => EnergyPoolArt(
                    look: look,
                    count: isActive ? 1 : 0,
                    total: 1,
                  ),
                  .chest || .fruit => EnergyPieceArt(
                    look: look,
                    index: 0,
                    isRested: !isActive,
                  ),
                  .button => Center(
                    child: EnergyToken(active: isActive, size: _artSize),
                  ),
                },
              ),
              Expanded(
                child: FittedBox(
                  fit: .scaleDown,
                  child: Text(
                    word,
                    style: context.texts.small.copyWith(
                      color: context.colors.ink,
                      fontWeight: .w700,
                      height: 1.1,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A chosen card on the board: what it is about to do, or why it cannot.
TableStatus _selectedStatus(
  TableActive active,
  CardCatalog catalog,
  PlayerSeat owner,
  CardInstance card,
  Widget? confirmButton,
) {
  final name = catalog.require(card.cardId).nameWithId;
  final canAttack = hintsOf(
    active,
    catalog,
  ).attackTargetsByAttacker.containsKey(card.instanceId);
  return TableStatus(
    key: const ValueKey('corsair_selected_status'),
    title: canAttack ? 'Attack with $name' : name,
    note: canAttack
        ? _whyWasted(active, catalog, owner, card)
        : _whyNot(active, catalog, owner, card),
    tone: .own,
    buttons: [?confirmButton],
  );
}

/// What speaks against the only ability that a card can use now, which could
/// also attack, or `null` if nothing does.
String? _whyWasted(
  TableActive active,
  CardCatalog catalog,
  PlayerSeat owner,
  CardInstance card,
) => switch (owner == active.bottomSeat
    ? usableAbilities(active, catalog, card)
    : const <CardAbility>[]) {
  [final ability] => wastedReason(
    ability,
    active.projectedState,
    owner,
    card,
    catalog,
  ),
  _ => null,
};

/// Why a chosen card of the board can do nothing, or `null` if it has an
/// ability that can be used.
String? _whyNot(
  TableActive active,
  CardCatalog catalog,
  PlayerSeat owner,
  CardInstance card,
) {
  final def = catalog.require(card.cardId);
  final abilities = def.abilitiesFor(.activateMain);
  if (abilities.isEmpty || owner != active.bottomSeat) {
    return def.type == .stage ? 'No ability to activate' : 'Cannot attack now';
  }
  if (!active.allows(.activate, catalog)) return 'Not in this phase';
  final engine = GameEngine(catalog);
  final view = active.projectedState;
  String? problem;
  for (final ability in abilities) {
    final refusal = engine.whyNotActivate(view, owner, card, ability);
    final reason = refusal == null
        ? wastedReason(ability, view, owner, card, catalog)
        : refusal.message.replaceAll('Energy', catalog.words.energy);
    if (reason == null) return null;
    problem ??= reason;
  }
  return problem;
}

TableStatus _gameOverStatus(
  BuildContext context,
  TableActive active,
  CardCatalog catalog, {
  required bool isPhone,
  required VoidCallback? onLeave,
}) {
  final projected = active.projectedState;
  final winner = switch (projected.winner) {
    null => 'Draw',
    final seat => 'Winner: ${active.handleOf(seat)}',
  };
  final reason = switch (projected.endReason) {
    .zeroLifeDamage => 'Zero ${catalog.words.life} Damage',
    .deckOut => 'Deck Out',
    .concede => 'Conceded',
    .disconnectForfeit => 'Disconnect Forfeit',
    .effect => 'Won by a card',
    .timeLimit => 'Out of Time',
    .roundTime => 'Ahead When Time Was Over',
    null => 'Match Ended',
  };
  final cubit = context.read<TableCubit>();
  final hasCheckpoint = cubit.canGoBackToCheckpoint;
  final checkpoint = NamedButton(
    name: 'corsair_back_to_checkpoint',
    kind: RealmButton.new,
    onPressed: () => unawaited(goBackToCheckpoint(context, cubit)),
    icon: RealmIcons.flagPennant,
    label: isPhone ? 'Checkpoint' : 'Back to Checkpoint',
  );
  // Only one button is the main one.
  Widget button({
    required String id,
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
    required bool isMain,
  }) => Semantics(
    identifier: id,
    child: isMain
        ? RealmButton(
            key: ValueKey(id),
            onPressed: onPressed,
            icon: Icon(icon),
            child: Text(label),
          )
        : RealmButton.outline(
            key: ValueKey(id),
            onPressed: onPressed,
            icon: Icon(icon),
            child: Text(label),
          ),
  );
  return TableStatus(
    key: const ValueKey('corsair_game_over_banner'),
    title: active.isTry ? 'Try over. $winner ($reason)' : '$winner ($reason)',
    note: rematchNote(active),
    tone: .over,
    buttons: [
      if (openRematch(active) case final rematch?)
        NamedButton(
          name: 'corsair_rematch',
          kind: RealmButton.new,
          onPressed: active.reconnecting
              ? null
              : () => unawaited(cubit.askForRematch()),
          icon: RealmIcons.arrowCounterClockwise,
          label: rematchLabel(rematch),
        ),
      if (active.isTry) ...[
        if (!hasCheckpoint)
          button(
            id: 'corsair_try_again',
            label: 'Try Again',
            icon: RealmIcons.arrowCounterClockwise,
            onPressed: cubit.tryAgain,
            isMain: false,
          ),
        button(
          id: 'corsair_back_to_review',
          label: isPhone && hasCheckpoint ? 'Review' : 'Back to Review',
          icon: RealmIcons.eye,
          onPressed: () => unawaited(cubit.backToReplay()),
          isMain: !hasCheckpoint,
        ),
      ] else ...[
        // Next to a checkpoint, it is in the menu of a phone.
        if (hasLocalReplay(active, cubit) && !(isPhone && hasCheckpoint))
          button(
            id: 'corsair_watch_local_replay',
            label: 'Review Match',
            icon: RealmIcons.eye,
            onPressed: () => reviewMatch(context, cubit),
            isMain: false,
          ),
        if (cubit.canPlayAgain)
          button(
            id: 'corsair_play_again',
            label: 'Play Again',
            icon: RealmIcons.arrowCounterClockwise,
            onPressed: () {
              RealmToasts.of(context).clear();
              unawaited(cubit.playAgain());
            },
            isMain: !hasCheckpoint,
          ),
      ],
      if (hasCheckpoint) checkpoint,
      if (cubit.canOpenOnlineReplay)
        button(
          id: 'corsair_watch_online_replay',
          label: 'Review Match',
          icon: RealmIcons.eye,
          onPressed: () => unawaited(_reviewOnlineMatch(context, cubit)),
          isMain: false,
        ),
      // A phone has no room for a third one beside the arrow that leaves.
      if (onLeave != null &&
          active.mode == .online &&
          active.ownSeat != null &&
          !isPhone)
        button(
          id: 'corsair_close_match',
          label: 'Close Match',
          icon: RealmIcons.signOut,
          onPressed: onLeave,
          isMain: false,
        ),
    ],
  );
}

void reviewMatch(BuildContext context, TableCubit cubit) {
  RealmToasts.of(context).clear();
  unawaited(cubit.openLocalReplay());
}

Future<void> _reviewOnlineMatch(BuildContext context, TableCubit cubit) async {
  final toasts = RealmToasts.of(context)..clear();
  if (await cubit.openOnlineReplay() case final problem?) {
    toasts.show('The replay did not open. $problem');
  }
}

/// Whether [active] is a match on this device that is over.
bool hasLocalReplay(TableActive active, TableCubit cubit) =>
    active.projectedState.isGameOver &&
    active.mode.isLocal &&
    cubit.buildLocalReplay() != null;

TableStatus _battleStatus(
  BuildContext context,
  TableActive active,
  CardCatalog catalog,
  ActiveBattle battle,
  String turn, {
  required Widget? confirmButton,
  required bool hasRoundButton,
}) {
  final colors = context.colors;
  final projected = active.projectedState;
  final words = catalog.words;
  final attacker = projected.findInPlay(battle.attackerInstanceId);
  final target = projected.findInPlay(battle.targetInstanceId);
  int powerOf((PlayerSeat, CardInstance)? found) =>
      found == null ? 0 : projected.effectivePower(found.$1, found.$2, catalog);
  String nameOf((PlayerSeat, CardInstance)? found, String otherwise) =>
      found == null ? otherwise : catalog.require(found.$2.cardId).nameWithId;
  final attackerPower = powerOf(attacker);
  final defenderPower = powerOf(target);
  final keywords = {
    if (attacker != null) ...[
      ...catalog.require(attacker.$2.cardId).keywords,
      ...projected.grantedKeywords(attacker.$2, catalog),
    ],
  };
  final rules = catalog.rules;
  final hits = keywords.contains(CardKeyword.doubleAttack) ? 2 : 1;
  final isLethal =
      target != null &&
      catalog.require(target.$2.cardId).type == .leader &&
      projected.boardOf(battle.defenderSeat).life.length <=
          (rules.lifeLoss == .atZero ? hits : 0);
  final gap = attackerPower - defenderPower;
  final isDefending = rules.tieHits ? gap < 0 : gap <= 0;
  // Red until the counters are enough, for the player who has to add them.
  final isSafe =
      isDefending &&
      attacker != null &&
      target != null &&
      battle.defenderSeat == projected.viewer.seat;
  // Counters come in thousands in games whose power does, too.
  final needed = !rules.tieHits
      ? gap
      : gap % 1000 == 0 && attackerPower >= 1000
      ? gap + 1000
      : gap + 1;
  return TableStatus(
    key: const ValueKey('corsair_battle_banner'),
    title:
        '${nameOf(attacker, 'Attacker')}, $attackerPower power vs '
        '${nameOf(target, 'Defender')}, $defenderPower power',
    powers: battle.attackerSeat == active.bottomSeat
        ? BattleSides(
            top: defenderPower,
            bottom: attackerPower,
            isTopAttacking: false,
          )
        : BattleSides(
            top: attackerPower,
            bottom: defenderPower,
            isTopAttacking: true,
          ),
    turn: turn,
    tone: isSafe ? .safe : .battle,
    badges: [
      if (attacker != null && target != null)
        HeaderBadge(
          key: const ValueKey('corsair_battle_outcome_badge'),
          label: isDefending
              ? 'Defending (+${-gap})'
              : 'Need +$needed to defend',
          background: isSafe
              ? colors.leaf
              : isDefending
              ? colors.leafSoft
              : colors.emberSoft,
          foreground: isSafe
              ? colors.ground
              : isDefending
              ? colors.onLeafSoft
              : colors.onEmberSoft,
        ),
      if (isLethal)
        HeaderBadge(
          key: const ValueKey('corsair_battle_lethal_badge'),
          label: 'LETHAL',
          background: colors.danger,
          foreground: colors.onDanger,
        ),
      if (battle.counterPowerBonus > 0)
        HeaderBadge(
          key: const ValueKey('corsair_battle_counter_badge'),
          label: '+${battle.counterPowerBonus} ${words.counter}',
          background: colors.emberSoft,
          foreground: colors.onEmberSoft,
        ),
      for (final keyword in const <CardKeyword>[
        .doubleAttack,
        .banish,
        .evasive,
      ])
        if (keywords.contains(keyword))
          HeaderBadge(
            key: ValueKey('corsair_battle_kw_${keyword.name}'),
            label: cardKeywordLabel(keyword, words),
            background: colors.brandSoft,
            foreground: colors.onBrandSoft,
          ),
    ],
    buttons: [
      if (hasRoundButton)
        ...const <Widget>[]
      else if (active.isViewerDefending && battle.step == .block)
        _actionButton(
          context,
          id: 'corsair_no_block',
          label: 'No Block',
          action: const DeclareBlockerAction(),
        )
      else if (active.isViewerDefending && battle.step == .counter)
        _actionButton(
          context,
          id: 'corsair_pass_counter',
          label: 'Pass ${words.counter}',
          action: const PassCounterStepAction(),
        ),
      ?confirmButton,
    ],
  );
}

/// The powers of a battle below each other, as the two sides of the table are.
@immutable
class const BattleSides({
  required final int top,
  required final int bottom,

  /// Whether the side at the top attacks, and not the one at the bottom.
  required final bool isTopAttacking,
});

String phaseLabelOf(ProjectedGameState state, CardCatalog catalog) {
  final GameRules(:turn, :attack) = catalog.rules;
  if (state.battle case final battle?) {
    String nameOf(RulesAction action, String otherwise) =>
        attack.phases.values
            .where((phase) => phase.actions.contains(action))
            .firstOrNull
            ?.name ??
        otherwise;
    return switch (battle.step) {
      .attack => 'Attack',
      .block => nameOf(.block, 'Block'),
      .counter => nameOf(.counter, catalog.words.counter),
      .damage => 'Damage',
    };
  }
  // The built-in game calls the phase what the pack calls Energy.
  if (turn != GameRules.builtIn.turn || state.phase == .main) {
    if (state.turnPhase(catalog.rules) case final phase?) return phase.name;
  }
  return switch (state.phase) {
    .chooseTurnOrder => 'Turn Order',
    .mulligan => 'Mulligan',
    .refresh => 'Refresh',
    .draw => 'Draw',
    .energy => catalog.words.energy,
    .main => 'Main',
    .end => 'End',
    .gameOver => 'Game Over',
  };
}

/// `A`, `A and B`, or `A, B, and C`.
String _listed(List<String> names) => switch (names) {
  [final one] => one,
  [final first, final second] => '$first and $second',
  _ => '${names.take(names.length - 1).join(', ')}, and ${names.last}',
};
