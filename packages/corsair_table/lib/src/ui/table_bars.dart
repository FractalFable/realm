part of 'game_table_screen.dart';

/// What goes on, and what the viewer can do about it. The column beside the
/// table and the bar of a phone show the same.
@immutable
class const _Status({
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
  final _Sides? powers,
  final List<Widget> badges = const [],
  final List<Widget> buttons = const [],
  final _Tone tone = .quiet,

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

enum _Tone {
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

/// What an option means that the engine calls [label]. Its ways to do nothing
/// are No, None, and none of a number, such as 'No Energy'.
InkButtonKind _kindOfOption(String label) =>
    label == 'No' || label == 'None' || label.startsWith('No ') ? .no : .go;

/// Says no to every ability that waits and does not have to happen.
Widget _skipAllButton(BuildContext context) => _actionButton(
  context,
  id: 'corsair_skip_ability',
  label: 'Skip All',
  action: const ConfirmAbilityAction(use: false, all: true),
  kind: .no,
);

/// Puts the Energy in the hand of the player back into the pool.
Widget _putBackButton(VoidCallback onPressed) => Semantics(
  identifier: 'corsair_put_back',
  child: InkButton(
    key: const ValueKey('corsair_put_back'),
    kind: .other,
    onPressed: onPressed,
    child: const Text('Put Back'),
  ),
);

/// Takes all Energy that is left in the pool.
Widget _takeAllButton(VoidCallback? onPressed) => Semantics(
  identifier: 'corsair_take_all_energy',
  child: InkButton(
    key: const ValueKey('corsair_take_all_energy'),
    onPressed: onPressed,
    child: const Text('Take All'),
  ),
);

/// The match has just ended, and [MatchEndNotice] tells the rest.
const _endingKey = ValueKey('corsair_match_ending');

/// What [active] is about right now. With [isOnPanel], a panel over the table has
/// the buttons that answer. With [isOnCard], the card itself has them, except for
/// the one that skips it.
_Status _statusOf(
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
      'Turn ${projected.turnNumber} · ${_phaseLabel(projected, catalog)}';
  if (projected.isGameOver) {
    // Who won, and the buttons for what comes next, would be there twice.
    if (isNews) return const _Status(key: _endingKey, title: 'Match over');
    return _gameOverStatus(
      context,
      active,
      catalog,
      isPhone: isPhone,
      onLeave: onLeave,
    );
  }

  if (projected.pendingPrompt case final prompt?) {
    final asked = _askedOf(active);
    if (asked == null) {
      return _Status(
        key: const ValueKey('corsair_waiting_prompt_banner'),
        title:
            'Waiting for '
            '${prompt.player == active.ownSeat ? 'you' : active.handleOf(prompt.player)}',
        turn: turn,
      );
    }
    final (title, buttons) = _questionOf(
      context,
      active,
      catalog,
      asked,
      onToken: onToken,
      chosenToken: chosenToken,
    );
    const key = ValueKey('corsair_prompt_banner');
    if (isOnPanel || isOnCard) {
      return _Status(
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
      return _Status(
        key: key,
        title: title,
        // The title says whether it can be fewer.
        count: maxTargets > 1
            ? '${chosen.length} / ${mostTargets(asked)}'
            : null,
        note: together.isEmpty ? null : together,
        tone: .asked,
        buttons: [
          ...buttons,
          if (minTargets == 0 && !hasRoundButton) const _SkipTargetsButton(),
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
    return _Status(
      key: key,
      title: title,
      // The rest of the card can be long, and this is what counts.
      note: asked is LifeTriggerPrompt
          ? triggerTextOf(catalog.require(asked.lifeCard.cardId), words)
          : null,
      card: hasRoundButton ? _askingCard(active, catalog, asked) : null,
      colors: _askingCard(active, catalog, asked)?.colors,
      tone: .asked,
      buttons: hasRoundButton && _placedIn(active) != null
          ? const []
          : hasRoundButton &&
                asked is ConfirmAbilityPrompt &&
                asked.canRefuseAny
          ? buttons.sublist(1)
          : buttons,
    );
  }

  if (onCancelRoom != null) {
    return _Status(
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
      return _Status(
        title: isGiving ? 'How many?' : 'Which card gets ${words.energy}?',
        tone: .asked,
        buttons: [
          // A finger has no other button, and little room beside the cards.
          if (onPutBack != null) ...[
            _putBackButton(onPutBack),
            if (onTakeAll != null) _takeAllButton(onTakeAll),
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
  return _Status(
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
            color: (mine ? _Tone.own : _Tone.quiet).colorsIn(context).$2,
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
            : _cardIn(active.projectedState, targetId)) ??
        _cardIn(active.projectedState, sourceInstanceId)) {
      final card? => catalog.require(card.cardId),
      null => null,
    },
  _ => null,
};

/// A question in a few words, and the buttons that answer it.
(String title, List<Widget> buttons) _questionOf(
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
      return (_whichFirst, [if (canRefuseAny) _skipAllButton(context)]);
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
      final card = _cardIn(active.projectedState, targetId);
      return (
        card == null
            ? 'Choose a place'
            : 'Choose a place for ${catalog.require(card.cardId).nameWithId}',
        [
          _actionButton(
            context,
            id: 'corsair_keep_spot',
            label: _keepSpot,
            action: _keptSpot(prompt),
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
          (targetId == null ? null : _cardIn(view, targetId)) ??
          _cardIn(view, sourceInstanceId);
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
              kind: _kindOfOption(label),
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
              _EnergyChoice(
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
class const _EnergyChoice({
  required final String id,
  required final String label,
  required final bool isChosen,
  required final VoidCallback? onPressed,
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
_Status _selectedStatus(
  TableActive active,
  CardCatalog catalog,
  PlayerSeat owner,
  CardInstance card,
  Widget? confirmButton,
) {
  final name = catalog.require(card.cardId).nameWithId;
  final canAttack = _resolveHints(
    active,
    catalog,
  ).attackTargetsByAttacker.containsKey(card.instanceId);
  return _Status(
    key: const ValueKey('corsair_selected_status'),
    title: canAttack ? 'Attack with $name' : name,
    note: canAttack ? null : _whyNot(active, catalog, owner, card),
    tone: .own,
    buttons: [?confirmButton],
  );
}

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

_Status _gameOverStatus(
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
  final checkpoint = Semantics(
    identifier: 'corsair_back_to_checkpoint',
    child: RealmButton(
      key: const ValueKey('corsair_back_to_checkpoint'),
      onPressed: () => unawaited(goBackToCheckpoint(context, cubit)),
      icon: const Icon(RealmIcons.flagPennant),
      child: Text(isPhone ? 'Checkpoint' : 'Back to Checkpoint'),
    ),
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
  return _Status(
    key: const ValueKey('corsair_game_over_banner'),
    title: active.isTry ? 'Try over. $winner ($reason)' : '$winner ($reason)',
    note: rematchNote(active),
    tone: .over,
    buttons: [
      if (openRematch(active) case final rematch?)
        Semantics(
          identifier: 'corsair_rematch',
          child: RealmButton(
            key: const ValueKey('corsair_rematch'),
            onPressed: active.reconnecting
                ? null
                : () => unawaited(cubit.askForRematch()),
            icon: const Icon(RealmIcons.arrowCounterClockwise),
            child: Text(rematchLabel(rematch)),
          ),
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
        if (_hasLocalReplay(active, cubit) && !(isPhone && hasCheckpoint))
          button(
            id: 'corsair_watch_local_replay',
            label: 'Review Match',
            icon: RealmIcons.eye,
            onPressed: () => _reviewMatch(context, cubit),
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

void _reviewMatch(BuildContext context, TableCubit cubit) {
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
bool _hasLocalReplay(TableActive active, TableCubit cubit) =>
    active.projectedState.isGameOver &&
    active.mode.isLocal &&
    cubit.buildLocalReplay() != null;

_Status _battleStatus(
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
  return _Status(
    key: const ValueKey('corsair_battle_banner'),
    title:
        '${nameOf(attacker, 'Attacker')}, $attackerPower power vs '
        '${nameOf(target, 'Defender')}, $defenderPower power',
    powers: battle.attackerSeat == active.bottomSeat
        ? _Sides(
            top: defenderPower,
            bottom: attackerPower,
            isTopAttacking: false,
          )
        : _Sides(
            top: attackerPower,
            bottom: defenderPower,
            isTopAttacking: true,
          ),
    turn: turn,
    tone: isSafe ? .safe : .battle,
    badges: [
      if (attacker != null && target != null)
        _HeaderBadge(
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
        _HeaderBadge(
          key: const ValueKey('corsair_battle_lethal_badge'),
          label: 'LETHAL',
          background: colors.danger,
          foreground: colors.onDanger,
        ),
      if (battle.counterPowerBonus > 0)
        _HeaderBadge(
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
          _HeaderBadge(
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

String _phaseLabel(ProjectedGameState state, CardCatalog catalog) {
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

/// The powers of a battle below each other, as the two sides of the table are.
@immutable
class const _Sides({
  required final int top,
  required final int bottom,

  /// Whether the side at the top attacks, and not the one at the bottom.
  required final bool isTopAttacking,
});

/// Two powers, large, with a sword at the one that attacks and a shield at the
/// other.
class const _Powers({
  required final _Sides sides,
  required final String label,
  required final TextStyle style,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    Widget sign({required bool isAttacking}) => Icon(
      isAttacking ? RealmIcons.sword : RealmIcons.shield,
      size: style.fontSize,
      color: style.color,
    );
    TableRow line(int power, {required bool isAttacking}) => TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: sign(isAttacking: isAttacking),
        ),
        Text('$power', textAlign: .end, style: style),
      ],
    );
    return Semantics(
      label: label,
      liveRegion: true,
      excludeSemantics: true,
      child: FittedBox(
        fit: .scaleDown,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          defaultVerticalAlignment: .middle,
          children: [
            line(sides.top, isAttacking: sides.isTopAttacking),
            line(sides.bottom, isAttacking: !sides.isTopAttacking),
          ],
        ),
      ),
    );
  }
}

/// Skips the steps of the bot.
Widget _skipButton(BuildContext context) => Semantics(
  identifier: 'corsair_skip_opponent',
  child: RealmButton.soft(
    key: const ValueKey('corsair_skip_opponent'),
    onPressed: context.read<TableCubit>().skipOpponentSteps,
    child: const Text('Skip'),
  ),
);

/// Gives Energy to a card: pressed before the card, or dragged onto it. `null`
/// in a game without that.
Widget? _giveButton(
  BuildContext context,
  TableActive active,
  CardCatalog catalog, {

  /// Whether it is on the mat, where the number above it says what is given.
  bool isInk = false,
}) {
  if (!catalog.rules.uses(.attach)) return null;
  final cubit = context.read<TableCubit>();
  final canAttach =
      active.allows(.attach, catalog) && active.bottomBoard.activeEnergy > 0;
  final onGive = canAttach ? cubit.toggleAttachEnergyMode : null;
  final give = isInk
      ? InkButton(
          key: const ValueKey('corsair_attach_energy'),
          onPressed: onGive,
          child: Text('Give', semanticsLabel: 'Give ${catalog.words.energy}'),
        )
      : RealmButton.outline(
          key: const ValueKey('corsair_attach_energy'),
          onPressed: onGive,
          child: Text('Give ${catalog.words.energy}'),
        );
  return Semantics(
    identifier: 'corsair_attach_energy',
    child: active.attachingEnergy
        ? isInk
              ? InkButton(
                  key: const ValueKey('corsair_attach_energy'),
                  kind: .other,
                  onPressed: cubit.toggleAttachEnergyMode,
                  child: const Text('Cancel'),
                )
              : RealmButton.soft(
                  key: const ValueKey('corsair_attach_energy'),
                  onPressed: cubit.toggleAttachEnergyMode,
                  child: const FittedBox(
                    fit: .scaleDown,
                    child: Text('Cancel'),
                  ),
                )
        : canAttach
        ? Draggable<EnergyTokenDrag>(
            data: const EnergyTokenDrag(),
            // What it fills is told by where the pointer itself is.
            dragAnchorStrategy: pointerDragAnchorStrategy,
            feedback: const FractionalTranslation(
              translation: Offset(-0.5, -0.5),
              child: EnergyToken(active: true, size: 40),
            ),
            child: give,
          )
        : give,
  );
}

/// The buttons that are there all the time: giving Energy to a card, or
/// skipping the steps of the bot, and the end of the turn.
class const _TurnButtons({
  required final TableActive active,
  required final CardCatalog catalog,

  /// Below each other, as wide as the column.
  final bool stacked = false,

  /// Where the player takes Energy from, instead of the button that gives it.
  final Widget? pool,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TableCubit>();
    final attach = active.opponentActing
        ? _skipButton(context)
        : _giveButton(context, active, catalog);
    // Always as high, so that nothing moves while the bot plays.
    final first = pool == null
        ? attach
        : SizedBox(
            height: stacked ? _poolSize.height + 4 : null,
            child: Center(
              widthFactor: 1,
              child: active.opponentActing ? attach : pool,
            ),
          );
    final endTurn = Semantics(
      identifier: 'corsair_end_turn',
      child: RealmButton(
        key: const ValueKey('corsair_end_turn'),
        onPressed: active.isViewerMainPhase
            ? () => unawaited(cubit.endTurn())
            : null,
        child: Text(_endLabel(active, catalog)),
      ),
    );
    return stacked
        ? Column(
            crossAxisAlignment: .stretch,
            spacing: 6,
            children: [?first, endTurn],
          )
        : FittedBox(
            fit: .scaleDown,
            child: Row(spacing: 6, children: [?first, endTurn]),
          );
  }
}

/// Whether the viewer sits at the table and it is not a recording.
bool _isSeated(TableActive active) =>
    active.mode != .replay && active.projectedState.viewer.seat != null;

/// The icons of the table: what is needed in a match, and a menu with the rest.
class const _TableIcons({
  required final TableActive active,
  required final CardCatalog catalog,
  required final VoidCallback onToggleActionLog,
  required final CardSort handSort,

  /// Whether there may be a keyboard.
  required final bool hasShortcuts,

  /// Whether there is room for a button that marks a moment. Otherwise it is in
  /// the menu.
  required final bool hasMarkButton,

  /// Turns the coach on or off. `null` where there can be none.
  required final VoidCallback? onToggleCoach,
  required final bool isCoached,

  /// Whether this is a lesson, in which the coach is a teacher.
  required final bool isLesson,

  /// Whether there is room for a button that does it. Otherwise it is in the
  /// menu.
  required final bool hasCoachButton,

  /// Leaves only the cards on the page. `null` where that is not here.
  required final VoidCallback? onWatchView,

  /// Sorts the hand. Without it, a button beside the hand does that.
  final ValueChanged<CardSort>? onSortHand,
  final ValueChanged<BuildContext>? onOpenSettings,

  /// Shows the treasures of both players, if nothing else on the page does.
  final VoidCallback? onOpenTreasures,
}) {
  String get _coachLabel => isLesson
      ? isCoached
            ? 'Turn off the teacher'
            : 'Turn on the teacher'
      : isCoached
      ? 'Turn off the coach'
      : active.mode == .online
      ? 'Ask the coach (the others see it)'
      : 'Ask the coach';

  List<Widget> build(BuildContext context) {
    final cubit = context.read<TableCubit>();
    return [
      if (active.hasReactions)
        ReactionButton(
          onSelected: active.reconnecting || active.emoteCoolingDown
              ? null
              : (emote) => unawaited(cubit.sendEmote(emote)),
        ),
      Semantics(
        identifier: 'corsair_combat_log',
        child: RealmIconButton(
          key: const ValueKey('corsair_combat_log'),
          tooltip: 'Action Log',
          icon: const Icon(RealmIcons.receipt),
          onPressed: onToggleActionLog,
        ),
      ),
      if (onWatchView case final onPressed?)
        _WatchViewButton(isOn: false, onPressed: onPressed),
      if (onToggleCoach case final onToggle? when hasCoachButton)
        Semantics(
          identifier: 'corsair_coach',
          toggled: isCoached,
          child: RealmIconButton(
            key: const ValueKey('corsair_coach'),
            tooltip: _coachLabel,
            icon: const Icon(RealmIcons.robot),
            color: isCoached ? context.colors.rare : null,
            onPressed: onToggle,
          ),
        ),
      if (hasMarkButton && cubit.canMarkMoment)
        Semantics(
          identifier: 'corsair_mark_moment',
          child: RealmIconButton(
            key: const ValueKey('corsair_mark_moment'),
            tooltip: 'Set a checkpoint (M)',
            icon: const Icon(RealmIcons.flagPennant),
            onPressed: () => markMoment(context, cubit),
          ),
        ),
      if (_menu(context, cubit) case final options when options.isNotEmpty)
        Semantics(
          identifier: 'corsair_table_menu',
          child: RealmMenuButton<VoidCallback>(
            key: const ValueKey('corsair_table_menu'),
            tooltip: 'More',
            icon: switch (WatchersScope.of(context)) {
              0 => const Icon(RealmIcons.moreVertical),
              final count => WatchedMenuIcon(count: count),
            },
            onSelected: (run) => run(),
            options: options,
          ),
        ),
    ];
  }

  List<RealmOption<VoidCallback>> _menu(
    BuildContext context,
    TableCubit cubit,
  ) {
    RealmOption<VoidCallback> option(
      String id,
      String label,
      VoidCallback run, {
      IconData? icon,
    }) => RealmOption(
      key: ValueKey(id),
      identifier: id,
      value: run,
      icon: icon == null ? null : Icon(icon),
      child: Text(label),
    );
    return [
      // Whether others may watch is in the settings.
      if ((WatchersScope.of(context), onOpenSettings) case (
        final count && > 0,
        final onOpen?,
      ))
        option(
          'corsair_watchers',
          watchersText(count),
          () => onOpen(context),
          icon: RealmIcons.eye,
        ),
      if (onToggleCoach case final onToggle? when !hasCoachButton)
        option('corsair_coach', _coachLabel, onToggle, icon: RealmIcons.robot),
      if (deckOpener(context, active) case final onOpen?)
        option(
          'corsair_view_deck',
          '${active.ownerOf(active.bottomSeat)} deck',
          onOpen,
          icon: RealmIcons.cards,
        ),
      if (onOpenTreasures case final onOpen?)
        option(
          'corsair_treasures',
          'Treasures',
          onOpen,
          icon: RealmIcons.package,
        ),
      if (onSortHand case final onSort? when _isSeated(active))
        for (final sort in CardSort.values)
          option(
            'corsair_hand_sort_${sort.name}',
            'Hand: ${sort.labelIn(catalog.words, unsorted: 'As drawn')}',
            () => onSort(sort),
            icon: sort == handSort ? RealmIcons.check : RealmIcons.arrowsDownUp,
          ),
      if (active.mode == .online)
        option(
          'corsair_mute_emotes_button',
          active.emotesMuted ? 'Show reactions' : 'Hide reactions',
          cubit.toggleMuteEmotes,
        ),
      if (onOpenSettings case final onOpen?)
        option(
          'corsair_table_settings',
          'Settings',
          () => onOpen(context),
          icon: RealmIcons.settings,
        ),
      if (hasShortcuts)
        option(
          'corsair_shortcuts_help',
          'Keyboard shortcuts',
          () => unawaited(showShortcutsHelpDialog(context, catalog: catalog)),
        ),
      if (!hasMarkButton && cubit.canMarkMoment)
        option(
          'corsair_mark_moment',
          'Set a checkpoint',
          () => markMoment(context, cubit),
          icon: RealmIcons.flagPennant,
        ),
      if (active.isTry && cubit.canGoBackToCheckpoint) ...[
        // Without a checkpoint, it is a button at the end.
        option(
          'corsair_try_again',
          'Start this try again',
          cubit.tryAgain,
          icon: RealmIcons.arrowCounterClockwise,
        ),
        option(
          'corsair_menu_checkpoint',
          'Back to checkpoint',
          () => unawaited(goBackToCheckpoint(context, cubit)),
          icon: RealmIcons.flagPennant,
        ),
      ],
      if (!hasShortcuts &&
          !active.isTry &&
          _hasLocalReplay(active, cubit) &&
          cubit.canGoBackToCheckpoint)
        option(
          'corsair_watch_local_replay',
          'Review match',
          () => _reviewMatch(context, cubit),
          icon: RealmIcons.eye,
        ),
      if (_hasLocalReplay(active, cubit))
        option(
          'corsair_copy_local_replay',
          'Copy replay',
          () => unawaited(_copyLocalReplayJson(context, cubit)),
          icon: RealmIcons.copy,
        ),
      if (active.mode != .replay)
        option(
          'corsair_report_problem',
          'Report a problem',
          () => unawaited(showReportProblemDialog(context, cubit: cubit)),
        ),
      if (active.isPlaying)
        option('corsair_concede', 'Concede', () async {
          String? who;
          if (active.mode == .bothSides) {
            // Not that the table turns while the player is asked.
            cubit.skipOpponentSteps();
            if (cubit.state case final TableActive now) who = now.bottomHandle;
          }
          if (await confirmConcedeDialog(context, who: who)) {
            await cubit.concede();
          }
        }),
    ];
  }
}

/// Leaves the table, or goes from a try back to the replay it came from.
Widget? _backButton(
  BuildContext context,
  TableActive active,
  VoidCallback? onLeave,
) {
  final onBack = active.isTry
      ? () => unawaited(context.read<TableCubit>().backToReplay())
      : onLeave;
  return onBack == null
      ? null
      : Semantics(
          identifier: 'corsair_back',
          child: RealmIconButton(
            key: const ValueKey('corsair_back'),
            tooltip: active.isTry ? 'Back to Review' : 'Back',
            icon: const Icon(RealmIcons.arrowLeft),
            onPressed: onBack,
          ),
        );
}

/// Says that the opponent is gone, and for how long they may be.
Widget? _offlineChip(
  BuildContext context,
  TableActive active,
  int Function()? nowMs,
) {
  if (active.mode != .online || active.opponentConnected) return null;
  final colors = context.colors;
  return switch (active.opponentReconnectDeadlineMs) {
    final deadline? => _Countdown(
      deadlineMs: deadline,
      nowMs: nowMs,
      builder: (_, seconds) => _HeaderBadge(
        key: const ValueKey('corsair_opponent_offline_chip'),
        label: 'Opponent offline · ${seconds}s',
        background: colors.dangerSoft,
        foreground: colors.onDangerSoft,
      ),
    ),
    null => _HeaderBadge(
      label: 'Opponent Offline',
      background: colors.dangerSoft,
      foreground: colors.onDangerSoft,
    ),
  };
}

/// How long the player whose move it is may still take, in [style] until it gets
/// close. `null` without a limit.
Widget? _turnClock(
  TableActive active,
  int Function()? nowMs, {
  required TextStyle style,

  /// Whether it is below the name of the opponent, so that the time of the other
  /// player needs a name.
  bool isBelowOpponent = false,
}) {
  final deadline = active.turnDeadline;
  if (deadline == null || active.projectedState.isGameOver) return null;
  final isOwn = deadline.seat == active.projectedState.viewer.seat;
  final who = isOwn ? 'you' : active.handleOf(deadline.seat);
  return _Countdown(
    deadlineMs: deadline.deadlineMs,
    nowMs: nowMs,
    builder: (context, seconds) {
      final time = '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';
      final text = isBelowOpponent && deadline.seat == active.bottomSeat
          ? '${isOwn ? 'You' : active.bottomHandle}: $time'
          : time;
      if (seconds > _lowSeconds) {
        return Semantics(
          container: true,
          label: 'Time left for $who: $time',
          excludeSemantics: true,
          child: Row(
            key: const ValueKey('corsair_turn_clock'),
            mainAxisSize: .min,
            spacing: 3,
            children: [
              Icon(RealmIcons.clock, size: style.fontSize, color: style.color),
              Text(
                text,
                // No wider or narrower each second.
                style: style.copyWith(fontFeatures: const [.tabularFigures()]),
              ),
            ],
          ),
        );
      }
      return Semantics(
        container: true,
        // Read once, and not again each second.
        liveRegion: isOwn,
        label: isOwn
            ? 'Less than a minute left, or you lose'
            : 'Less than a minute left for $who',
        excludeSemantics: true,
        child: _HeaderBadge(
          key: const ValueKey('corsair_turn_clock'),
          label: isOwn ? '$time or you lose' : text,
          background: context.colors.danger,
          foreground: context.colors.onDanger,
        ),
      );
    },
  );
}

/// From when on the time that is left stands out.
const _lowSeconds = 60;

/// The name of a player, their hand if it is hidden, and their Energy. What
/// they say appears here, so that it covers no card.
class const _PlayerStrip({
  required final TableActive active,
  required final ProjectedPlayerBoard board,
  required final String handle,
  required final CardCatalog catalog,

  /// In one line, as in the bar of a phone.
  required final bool inLine,

  /// Whether it is to be seen from further away.
  final bool isLarge = false,

  /// Beside the name.
  final Widget? trailing,

  /// Beside the Energy, unless all is in one line.
  final Widget? besideEnergy,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final hasTurn = active.projectedState.activePlayer == board.seat;
    // Large text needs the line for what there is to do.
    final hasHandLine =
        isLarge && MediaQuery.textScalerOf(context).scale(10) <= 13;
    final name = NameWithCoach(
      active: active,
      seat: board.seat,
      name: Text(
        handle,
        maxLines: 1,
        overflow: .ellipsis,
        style: context.texts.name.copyWith(
          color: hasTurn ? context.colors.brand : null,
        ),
      ),
    );
    final hand = board.visibleHand != null && active.mode != .replay
        ? null
        : EffectAnchor(
            place: .hand(board.seat),
            child: _HandCount(
              count: board.handCount,
              isMine: board.seat == active.bottomSeat,
              isLarge: hasHandLine,
            ),
          );
    final energy = EffectAnchor(
      place: .energy(board.seat),
      child: EnergyCount(
        board: board,
        label: catalog.words.energy,
        isLarge: isLarge,
      ),
    );
    return ReactionBubbleArea(
      seat: board.seat,
      handle: handle,
      reaction: active.emotes[board.seat],
      child: inLine
          ? FittedBox(
              fit: .scaleDown,
              child: Row(spacing: 10, children: [name, ?hand, energy]),
            )
          : Column(
              crossAxisAlignment: .stretch,
              spacing: 4,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Expanded(child: name),
                    if (!hasHandLine) ?hand,
                    ?trailing,
                  ],
                ),
                if (hasHandLine) ?hand,
                if (besideEnergy case final beside?)
                  // Below each other where large text needs the room.
                  Wrap(
                    alignment: .spaceBetween,
                    crossAxisAlignment: .center,
                    spacing: 8,
                    children: [energy, beside],
                  )
                else
                  Align(alignment: .centerLeft, child: energy),
              ],
            ),
    );
  }
}

/// How many cards are in a hand that the viewer cannot see. What somebody can
/// still do depends on it, so it has to be found at a glance.
class const _HandCount({
  required final int count,

  /// Whether it is the hand of the side at the bottom of the table.
  required final bool isMine,

  /// Whether there is a line for it, with the back of each card.
  required final bool isLarge,
}) extends StatelessWidget {
  static const _back = Size(28, 39);

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final colors = context.colors;
    final label = Text(
      'Hand',
      style: texts.small.copyWith(color: colors.ink, fontWeight: .w600),
    );
    final number = Text(
      '$count',
      style: (isLarge ? texts.title : texts.name).copyWith(
        fontFamily: texts.name.fontFamily,
        color: colors.ink,
        fontWeight: .w800,
        height: 1.1,
      ),
    );
    final backs = SizedBox(
      height: _back.height,
      child: LayoutBuilder(
        builder: (_, box) {
          // Closer to each other the more there are.
          final step = count < 2
              ? 0.0
              : math.min(
                  _back.width * 0.7,
                  (box.maxWidth - _back.width) / (count - 1),
                );
          return Stack(
            children: [
              for (var i = 0; i < count; i++)
                Positioned(
                  left: i * step,
                  child: CardBackTile(
                    isMine: isMine,
                    width: _back.width,
                    height: _back.height,
                  ),
                ),
            ],
          );
        },
      ),
    );
    return Semantics(
      container: true,
      label: 'Hand: $count',
      excludeSemantics: true,
      child: isLarge
          ? Row(
              spacing: 8,
              children: [
                label,
                number,
                Expanded(child: backs),
              ],
            )
          : DecoratedBox(
              decoration: BoxDecoration(
                color: colors.leafSoft,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colors.lineStrong),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                child: Row(
                  mainAxisSize: .min,
                  spacing: 5,
                  children: [label, number],
                ),
              ),
            ),
    );
  }
}

/// The one bar at the top of a phone.
class const _TopBar({
  required final TableActive active,
  required final CardCatalog catalog,
  required final _TableIcons icons,
  final VoidCallback? onBack,
  final int Function()? nowMs,
}) extends StatelessWidget {
  static const height = 48.0;

  @override
  Widget build(BuildContext context) {
    final offline = _offlineChip(context, active, nowMs);
    final clock = _turnClock(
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
            ?_backButton(context, active, onBack),
            Expanded(
              child: Column(
                mainAxisAlignment: .center,
                children: [
                  Flexible(
                    child: _PlayerStrip(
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
class const _BottomBar({
  required final TableActive active,
  required final CardCatalog catalog,
  required final _Status status,

  /// Where the player takes Energy from, if not with a button.
  required final Widget? pool,

  /// Puts back what the player has taken from the [pool], if there is some.
  required final VoidCallback? onPutBack,

  /// Takes the rest of the [pool], if there is some.
  required final VoidCallback? onTakeAll,

  /// How much of the screen below the bar belongs to the phone, such as for the
  /// swipe that closes the app. The bar only gives it its color.
  required final double phoneEdge,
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
        builder: (_, state) => _PendingTriggerQueueTray(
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
    final seated = _isSeated(active);
    final energy = EffectAnchor(
      place: .energy(active.bottomSeat),
      child: EnergyCount(
        board: active.bottomBoard,
        label: catalog.words.energy,
      ),
    );
    final player = !seated
        // Nothing else names this player.
        ? _PlayerStrip(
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
      final sides? => _Powers(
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
            _TurnButtons(active: active, catalog: catalog, pool: pool),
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
                                  _putBackButton(onPutBack),
                                  if (onTakeAll != null)
                                    _takeAllButton(onTakeAll),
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

/// Everything that is not a card, in a column beside the table: the opponent at
/// the top, the player at the bottom, and between them what a card says and what
/// there is to do.
class const _SideRail({
  required final TableActive active,
  required final CardCatalog catalog,
  required final _Status status,
  required final _TableIcons icons,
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
}) extends StatelessWidget {
  /// How wide it is on a page that is [width] wide.
  static double widthFor(double width) => (width * 0.155).clamp(212, 380);

  /// Whether five buttons of 48 pixels fit beside each other, with the padding.
  static bool hasRoomToMark(double width) => widthFor(width) >= 5 * 48 + 16;

  /// The card that the question is about, or that is chosen.
  PreviewedCard? _card() {
    final view = active.projectedState;
    final source = switch (_askedOf(active)) {
      LifeTriggerPrompt(:final lifeCard) when isTall => lifeCard.cardId,
      ConfirmAbilityPrompt(:final trigger, :final others)
          when others.every((t) => t.sourceCardId == trigger.sourceCardId) =>
        trigger.sourceCardId,
      ChooseOptionPrompt(:final sourceInstanceId) ||
      SelectTargetsPrompt(
        :final sourceInstanceId,
      ) => _cardIn(view, sourceInstanceId)?.cardId,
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
    final card = id == null ? null : _cardIn(view, id);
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
    final seated = _isSeated(active);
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
                  ?_backButton(context, active, onBack),
                  const Spacer(),
                  ...icons.build(context),
                ],
              ),
              _PlayerStrip(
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
              if (_offlineChip(context, active, nowMs) case final chip?)
                Align(
                  alignment: .centerLeft,
                  child: FittedBox(child: chip),
                ),
              if (active.reconnecting) const _ReconnectingBanner(),
              if (active.errorBanner case final message?)
                _ErrorBanner(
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
              _PlayerStrip(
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
                _TurnButtons(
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
  required final _Status status,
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
          _PendingTriggerQueueTray(
            active: active,
            catalog: catalog,
            compact: true,
          ),
        // What only shows at times is above the panel, whose lower edge and main
        // button then stay where they are.
        if (isRoomy)
          _SelectionActions(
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
                if (_turnClock(
                      active,
                      nowMs,
                      style: texts.name.copyWith(color: foreground),
                    )
                    case final clock?)
                  Center(
                    child: FittedBox(fit: .scaleDown, child: clock),
                  ),
                if (status.powers case final sides?)
                  _Powers(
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
                    status.buttons.first is! _EnergyChoice)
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

/// `A`, `A and B`, or `A, B, and C`.
String _listed(List<String> names) => switch (names) {
  [final one] => one,
  [final first, final second] => '$first and $second',
  _ => '${names.take(names.length - 1).join(', ')}, and ${names.last}',
};
