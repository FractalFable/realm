import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../../cubit/table_cubit.dart';
import '../../cubit/table_state.dart';
import '../ability_labels.dart';
import '../card_art.dart';
import '../card_buttons.dart';
import '../card_picker.dart';
import '../card_preview.dart';
import '../card_sort.dart';
import '../card_tile.dart';
import '../deck_dialog.dart';
import '../energy_gauge.dart';
import '../energy_row.dart';
import '../game_table_screen.dart';
import '../life_area.dart';
import '../pile_places.dart';
import '../playmat_plan.dart';
import '../table_dialogs.dart';
import '../table_effects.dart';
import '../table_zones.dart';
import '../wheel_listener.dart';
import 'match_questions.dart';
import 'table_edges.dart';

/// What the cards of one side lie on.
class const BoardGround({
  required final bool isBottom,
  required final bool hasTurn,

  /// Whether it is a mat of its own with a line around it, and not half of the
  /// page.
  final bool isFramed = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final look = LookScope.of(context);
    final mat = look.isOneMat ? look.mine.mat : look.side(isMine: isBottom).mat;
    // The half of whoever has the turn is lit up. Who has to act now is another
    // question, and PriorityMark answers it. Over a design, it is a veil:
    // thinner there, and thicker the less the player wants to see of the mat.
    final ground = hasTurn
        ? Color.lerp(colors.ground, colors.brandSoft, 0.5)!
        : colors.sunken;
    final veil = look.veil + (hasTurn ? 0 : 0.16);
    final zone = OnMat(
      design: look.isOneMat ? null : mat,
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 250),
        decoration: BoxDecoration(
          color: mat == null ? ground : ground.withValues(alpha: veil),
          borderRadius: isFramed ? PlaymatPlan.corners : null,
          border: isFramed
              ? Border.all(
                  color: hasTurn ? colors.brand : colors.lineStrong,
                  width: 2,
                )
              : Border.symmetric(horizontal: BorderSide(color: colors.line)),
        ),
      ),
    );
    return isFramed
        ? ClipRRect(borderRadius: PlaymatPlan.corners, child: zone)
        : zone;
  }
}

class BoardZoneSection extends StatelessWidget {
  const BoardZoneSection({
    required this.active,
    required this.board,
    required this.handle,
    required this.catalog,
    required this.compact,
    required this.metrics,
    required this.hasCardButtons,
    required this.answersOn,
    required this.isBottom,
    required this.edge,
    required this.pool,
    required this.pendingMultiTargets,
    required this.unconfirmed,
    required this.isMakingRoom,
    required this.givingTo,
    required this.held,
    required this.heldOver,
    required this.isHeldByTouch,
    required this.onWheel,
    required this.unanswered,
    required this.onGiveEnergy,
    required this.drag,
    required this.onDragStart,
    required this.onDropAttack,
    required this.onBoardTap,
    required this.onSpotTap,
    required this.trashSort,
    required this.onSortTrash,
    required this.ideaCards,
    super.key,
  });

  final TableActive active;
  final ProjectedPlayerBoard board;
  final String handle;
  final CardCatalog catalog;
  final bool compact;
  final TableMetrics metrics;

  /// Whether all that a card can do is on the card itself. Otherwise the cards
  /// are small, and once one is chosen, its buttons are elsewhere.
  final bool hasCardButtons;

  /// The card with the buttons that answer the question of the match. It can be
  /// one of the opponent.
  final Set<String> answersOn;
  final bool isBottom;

  /// How much room the cards leave on each side. If there is any, they also
  /// leave a line between the boards.
  final double edge;

  /// Where the player takes Energy from, if that is on their playmat.
  final Widget? pool;
  final List<String> pendingMultiTargets;

  /// The one card that is chosen, but not confirmed.
  final String? unconfirmed;

  /// Whether one of the player's Characters has to make room for another one.
  final bool isMakingRoom;

  /// The card for which the player is choosing how much Energy it gets.
  final String? givingTo;

  /// The cards that the coach has an idea about.
  final Set<String> ideaCards;

  /// How much Energy the player holds, and the card that the pointer is on.
  final int held;
  final String? heldOver;
  final bool isHeldByTouch;
  final void Function(PointerScrollEvent event, {String? card}) onWheel;

  /// The Energy that a card has got, but not by the word of the match yet.
  final ({String id, int amount})? unanswered;
  final void Function(String id, int amount) onGiveEnergy;

  /// The card that the player drags.
  final TableDrag drag;
  final VoidCallback onDragStart;

  /// The player lets go of the arrow from a card.
  final ValueChanged<String> onDropAttack;
  final ValueChanged<String> onBoardTap;

  /// The player taps a free place, while a Character of the hand is chosen or
  /// the match asks where one goes.
  final ValueChanged<int> onSpotTap;

  /// How the player looks at the cards of a trash.
  final CardSort trashSort;
  final ValueChanged<CardSort> onSortTrash;

  @override
  Widget build(BuildContext context) {
    final words = catalog.words;

    final look = LookScope.of(context);
    // What the cards of this side lie on.
    final mat = look.isOneMat ? look.mine.mat : look.side(isMine: isBottom).mat;

    final TableMetrics(:stacked, :gap, :sideWidth, :cardHeight, :plan) =
        metrics;
    final seat = board.seat;
    final seen = pilesSeen(context, board);
    final life = EffectAnchor(
      place: .life(seat),
      child: LifeArea(
        life: seen.life,
        catalog: catalog,
        isMine: isBottom,
        width: sideWidth,
        height: plan?.life.height ?? cardHeight,
        onInspect: (def) => unawaited(
          showCardInspectorDialog(context, definition: def, words: words),
        ),
      ),
    );
    // The opponent's stays closed.
    final onOpenDeck = isBottom ? deckOpener(context, active) : null;
    final pileHeight = stacked ? cardHeight : (cardHeight - gap) / 2;
    final topOfTrash = catalog[seen.trash.lastOrNull?.cardId ?? ''];
    final trash = Semantics(
      identifier: 'corsair_trash_pile_${seat.name}',
      child: CardPile(
        key: ValueKey('corsair_trash_${board.seat.name}'),
        label: words.trash,
        words: words,
        count: seen.trash.length,
        width: plan?.trash.width ?? sideWidth,
        height: plan?.trash.height ?? pileHeight,
        top: topOfTrash,
        onPressed: () => unawaited(
          showTrashViewerDialog(
            context,
            title:
                '${active.ownSeat == board.seat ? 'Your' : handle} ${words.trash}',
            cards: board.trash,
            catalog: catalog,
            artBuilder: CardArtScope.maybeOf(context),
            sort: trashSort,
            onSort: onSortTrash,
          ),
        ),
      ),
    );
    final piles = [
      EffectAnchor(
        place: .deck(seat),
        child: Semantics(
          identifier: onOpenDeck == null ? null : 'corsair_deck_pile',
          tooltip: onOpenDeck == null ? null : 'Look through the deck',
          child: CardPile(
            key: ValueKey('corsair_deck_${seat.name}'),
            label: 'Deck',
            words: words,
            isMine: isBottom,
            count: seen.deck,
            width: plan?.deck.width ?? sideWidth,
            height: pileHeight,
            onPressed: onOpenDeck,
          ),
        ),
      ),
      EffectAnchor(
        place: .trash(seat),
        child: topOfTrash == null
            ? trash
            : PreviewOnHover(
                card: PreviewedCard(definition: topOfTrash, words: words),
                child: trash,
              ),
      ),
    ];
    // Where the card of the hand that is dragged comes to lie.
    final played = isBottom ? _dragged?.type : null;
    final isFull = board.characters.length >= catalog.rules.maxCharacters;
    final landing = switch (played) {
      .stage => 'stage',
      .character when !isFull => 'char_${drag.spot ?? board.firstFreeSpot}',
      _ => null,
    };
    // Each free place can be chosen for a Character of the hand.
    final canPlace = isBottom && !isFull && _isCharacterChosen;
    final choosesSpot = canPlace || played == .character && !isFull;
    // Or for one that an effect has just played.
    final askedSpots = isBottom ? placedIn(active)?.spots : null;
    bool isOffered(int spot) => askedSpots?.contains(spot) ?? choosesSpot;
    Widget place(
      CardInstance? card,
      String name,
      String label,
      IconData icon, {
      int? spot,
      VoidCallback? onPlace,
    }) => _LandingMark(
      name: '${seat.name}_$name',
      isShown:
          name == landing || spot != null && card == null && isOffered(spot),
      isOver: name == landing && drag.isOverTable,
      child: _ZoneSlotSwitcher(
        size: Size(metrics.cardWidth, metrics.cardHeight),
        child: card == null
            ? EmptySlot(
                key: ValueKey('zone_empty_$name'),
                label: label,
                icon: icon,
                metrics: metrics,
                isOnDesign: mat != null,
                onPlace: onPlace,
                identifier: 'corsair_place_$name',
              )
            : KeyedSubtree(
                key: ValueKey(
                  'zone_${name.split('_').first}_${card.instanceId}',
                ),
                child: _buildPlayCardTile(context, card),
              ),
      ),
    );
    final leaderAndStage = [
      _buildPlayCardTile(context, board.leader),
      place(board.stage, 'stage', words.stage, RealmIcons.castleTurret),
    ];
    final places = TableMetrics.placesOn(
      board,
      allowed: catalog.rules.maxCharacters,
    );
    final characters = [
      for (var i = 0; i < places; i++)
        _spotAnchor(
          i,
          place(
            board.laidOn(i),
            'char_$i',
            '${words.character} ${i + 1}',
            RealmIcons.user,
            spot: i,
            onPlace: canPlace || (askedSpots?.contains(i) ?? false)
                ? () => onSpotTap(i)
                : null,
          ),
        ),
    ];
    if (plan != null) {
      return _LandingMark(
        name: '${seat.name}_board',
        isShown: played != null && landing == null && drag.isOverTable,
        isOver: true,
        child: _onMat(
          plan,
          life: life,
          leader: leaderAndStage.first,
          stage: leaderAndStage.last,
          deck: piles.first,
          trash: piles.last,
          characters: characters,
        ),
      );
    }
    // The Characters of both players face each other across the middle.
    final rows = stacked
        ? [
            [life, ...leaderAndStage, ...piles],
            characters,
          ]
        : [
            [
              life,
              ...leaderAndStage,
              if (characters.isNotEmpty)
                ZoneDivider(
                  key: ValueKey('corsair_zone_divider_${seat.name}'),
                  height: cardHeight,
                  isOnDesign: mat != null,
                ),
              ...characters,
              Column(spacing: gap, children: piles),
            ],
          ];
    // Fills the board, and scrolls only where that is not possible.
    final boardRows = LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: .horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisAlignment: .center,
            spacing: gap,
            children: [
              for (final row in isBottom ? rows.reversed : rows)
                ConstrainedBox(
                  constraints: BoxConstraints(minWidth: box.maxWidth),
                  child: Row(
                    mainAxisAlignment: .spaceEvenly,
                    spacing: gap,
                    children: row,
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    // What it lies on is below the light of PriorityMark, see BoardGround.
    final zone = Padding(
      // As wide as the lines at the edges of the ground.
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Padding(
        padding: edge > 0
            ? EdgeInsets.fromLTRB(
                edge,
                gap + (isBottom ? TableEdges.bandHeight / 2 : 0),
                edge,
                gap + (isBottom ? 0 : TableEdges.bandHeight / 2),
              )
            : EdgeInsets.symmetric(horizontal: compact ? 6 : 12, vertical: gap),
        child: boardRows,
      ),
    );
    // An Event has no place of its own, and neither has a Character that needs
    // another one to make room.
    return _LandingMark(
      name: '${seat.name}_board',
      isShown: played != null && landing == null && drag.isOverTable,
      isOver: true,
      child: zone,
    );
  }

  /// Everything in its place on a playmat.
  Widget _onMat(
    PlaymatPlan plan, {
    required Widget life,
    required Widget leader,
    required Widget stage,
    required Widget deck,
    required Widget trash,
    required List<Widget> characters,
  }) {
    Widget at(Rect place, Widget child) => Positioned.fromRect(
      rect: isBottom ? place : plan.turned(place),
      child: Center(child: child),
    );
    final label = catalog.words.energy;
    return Stack(
      // A glow goes beyond its card.
      clipBehavior: .none,
      children: [
        at(plan.life, life),
        at(
          plan.energyDeck,
          EnergyDeckPile(count: board.energyDeck, label: label),
        ),
        at(
          plan.energy,
          EffectAnchor(
            place: .energy(board.seat),
            child: pool ?? EnergyRow(board: board, label: label),
          ),
        ),
        at(plan.trash, trash),
        at(plan.deck, deck),
        at(plan.stage, stage),
        at(plan.leader, leader),
        for (final (i, character) in characters.indexed)
          at(plan.spot(i), character),
      ],
    );
  }

  /// Tells where the place [index] for a Character is. Cards are only carried to
  /// the side at the bottom.
  Widget _spotAnchor(int index, Widget child) =>
      isBottom ? EffectAnchor(place: .spot(index), child: child) : child;

  /// Whether the player has chosen a Character of the hand that can be played.
  bool get _isCharacterChosen {
    final id = active.selectedHandInstanceId;
    final card = board.visibleHand
        ?.where((card) => card.instanceId == id)
        .firstOrNull;
    return card != null &&
        active.isInteractive &&
        active.allows(.play, catalog) &&
        catalog.require(card.cardId).type == .character &&
        hintsOf(active, catalog).playableHandIds.contains(id);
  }

  /// The card of the hand that the player is about to play.
  CardDefinition? get _dragged {
    final id = drag.play?.id;
    return board.visibleHand
        ?.where((card) => card.instanceId == id)
        .map((card) => catalog.require(card.cardId))
        .firstOrNull;
  }

  Widget _buildPlayCardTile(BuildContext context, CardInstance card) =>
      CardButtons(
        buttons: _buttonsOn(context, card),
        colors: catalog.require(card.cardId).colors,
        place: .card(card.instanceId),
        isAsked: answersOn.contains(card.instanceId),
        isChosen: active.selectedAttackerInstanceId == card.instanceId,
        rested: cardSeen(context, card).rested,
        isSmall: !hasCardButtons,
        child: _playCardTile(context, card),
      );

  /// What can be done with [card] or has to be answered about it.
  List<CardButton> _buttonsOn(BuildContext context, CardInstance card) {
    final cubit = context.read<TableCubit>();
    if (answersOn.contains(card.instanceId)) {
      return switch (askedOf(active)) {
        final ConfirmAbilityPrompt asked => [
          for (final (index, label) in offersOnCard(
            asked,
            card.instanceId,
            catalog,
          ))
            CardButton(
              id: index == 0
                  ? 'corsair_use_ability'
                  : 'corsair_use_ability_$index',
              label: label,
              onPressed: () => _useOffered(context, index),
            ),
        ],
        ChooseOptionPrompt(:final labels) => [
          for (final (index, label) in labels.indexed)
            CardButton(
              id: 'corsair_option_$index',
              label: label,
              isRefusal: kindOfOption(label) == .no,
              onPressed: () =>
                  unawaited(cubit.submitAction(ChooseOptionAction(index))),
            ),
        ],
        _ => const [],
      };
    }
    // A tap on a card of this side means something else while one is chosen.
    if (!isBottom || _isChoosing || givingTo != null) return const [];
    final isChosen = active.selectedAttackerInstanceId == card.instanceId;
    if (isChosen && !hasCardButtons) return const [];
    final usable = usableAbilities(active, catalog, card);
    final def = catalog.require(card.cardId);
    // Also when the others are used up: which one is left?
    final hasSeveral = def.abilitiesFor(.activateMain).length > 1;
    // A small card has no room to say which one is left.
    final asksWhich =
        usable.length > 1 || usable.isNotEmpty && hasSeveral && !hasCardButtons;
    if (asksWhich && !isChosen) {
      // Which one is asked once the card is chosen, and not on all of it before.
      return [
        CardButton(
          id: 'corsair_board_abilities',
          label: 'Activate',
          onPressed: () => onBoardTap(card.instanceId),
        ),
      ];
    }
    return [
      for (final ability in usable)
        CardButton(
          id: 'corsair_board_activate_${ability.id}',
          // What it costs is on the card. It only tells several of them apart.
          label: hasSeveral
              ? activateMainLabel(
                  ability,
                  card: def,
                  words: catalog.words,
                  alreadyUsed: false,
                  isBrief: true,
                )
              : 'Activate',
          onPressed: () =>
              unawaited(cubit.activateAbility(card.instanceId, ability.id)),
        ),
    ];
  }

  /// Uses the ability [index] of those that the match offers.
  void _useOffered(BuildContext context, int index) {
    final isOrder = switch (askedOf(active)) {
      ConfirmAbilityPrompt(others: [_, ...]) => true,
      _ => false,
    };
    unawaited(
      context.read<TableCubit>().submitAction(
        ConfirmAbilityAction(use: true, index: isOrder ? index : null),
      ),
    );
  }

  /// Which ability a tap on the card [id] uses, if it is the only one there.
  int? _offeredOn(String id) => switch (askedOf(active)) {
    final ConfirmAbilityPrompt asked when answersOn.contains(id) =>
      switch (offersOnCard(asked, id, catalog)) {
        [(final index, _)] => index,
        _ => null,
      },
    _ => null,
  };

  Widget _playCardTile(BuildContext context, CardInstance card) {
    final projected = active.projectedState;
    final def = catalog.require(card.cardId);
    // How the card looks. What can be done with it is up to the match.
    final (seen, face) = switch (unanswered) {
      (:final id, :final amount) when id == card.instanceId => (
        projected.ifGiven(board.seat, id, amount),
        card.copyWith(attachedEnergy: card.attachedEnergy + amount),
      ),
      _ => (projected, card),
    };
    final power = seen.effectivePower(board.seat, face, catalog);
    final cost = def.cost == null ? null : seen.effectiveCost(face, catalog);
    final grantedKeywords = seen.grantedKeywords(face, catalog);
    final battle = projected.battle;
    final inBattle =
        battle != null &&
        (battle.attackerInstanceId == card.instanceId ||
            battle.targetInstanceId == card.instanceId);
    final hints = hintsOf(active, catalog);
    final isSelected =
        active.selectedAttackerInstanceId == card.instanceId ||
        givingTo == card.instanceId ||
        unconfirmed == card.instanceId ||
        pendingMultiTargets.contains(card.instanceId);
    // An attack that is being aimed already looks like the battle.
    final aimedAt = drag.aimedAt;
    final isAimed =
        aimedAt != null &&
        (aimedAt == card.instanceId || drag.attack?.id == card.instanceId);
    final isHighlighted = !isAimed && _isCardHighlighted(card, hints);
    final isTargeted = projected.targetedIds.contains(card.instanceId);
    final canActivate =
        isBottom && usableAbilities(active, catalog, card).isNotEmpty;
    final numbers = numbersSeen(context, card.instanceId, (
      power: power,
      cost: cost,
      keywords: grantedKeywords,
    ));
    final tile = EffectAnchor(
      place: .card(card.instanceId),
      child: BoardCardTile(
        key: ValueKey('corsair_card_${card.instanceId}'),
        definition: def,
        words: catalog.words,
        instance: cardSeen(context, face),
        effectivePower: numbers.power,
        effectiveCost: numbers.cost,
        grantedKeywords: numbers.keywords,
        width: metrics.cardWidth,
        inPlay: true,
        cue: _cueFor(card),
        selected: isSelected,
        place: placeAmong(pendingMultiTargets, card.instanceId),
        pilePlace: chosenPlace(
          projected,
          askedOf(active),
          pendingMultiTargets,
          card.instanceId,
        ),
        highlighted: isHighlighted,
        faded:
            !isHighlighted &&
            !isSelected &&
            !inBattle &&
            !isAimed &&
            !isTargeted &&
            _isChoosing,
        cannotAttack: _cannotAttack(card, def),
        inBattle: inBattle || isAimed,
        isWaiting: answersOn.contains(card.instanceId),
        isAbout:
            !answersOn.contains(card.instanceId) &&
            (aboutOf(active) == card.instanceId ||
                switch (askedOf(active)) {
                  ConfirmAbilityPrompt(:final trigger) =>
                    trigger.savesToo.contains(card.instanceId),
                  _ => false,
                }),
        isTargeted: isTargeted,
        isBlocker: projected.isBlocker(card, catalog),
        isIdea: ideaCards.contains(card.instanceId),
        onTap: !active.isInteractive
            ? null
            : switch (_offeredOn(card.instanceId)) {
                // All of the card is as good as the word on it.
                final index? => () => _useOffered(context, index),
                null => () => onBoardTap(card.instanceId),
              },
        onInspect: () => unawaited(
          showCardInspectorDialog(
            context,
            definition: def,
            words: catalog.words,
            instance: face,
            effectivePower: power,
            effectiveCost: cost,
            grantedKeywords: grantedKeywords,
            canActivateAbilities: canActivate,
            onActivateAbility: canActivate
                ? (abilityId) => unawaited(
                    context.read<TableCubit>().activateAbility(
                      card.instanceId,
                      abilityId,
                    ),
                  )
                : null,
          ),
        ),
      ),
    );

    final hoverable = PreviewOnHover(
      card: PreviewedCard(
        definition: def,
        words: catalog.words,
        power: power,
        cost: cost,
        grantedKeywords: grantedKeywords,
      ),
      child: tile,
    );

    final canAttackFrom =
        isBottom &&
        active.isViewerMainPhase &&
        // A click that slips a little still gives it to the card.
        held == 0 &&
        hints.attackTargetsByAttacker.containsKey(card.instanceId);
    final wrappedSource = canAttackFrom
        ? DragSource(
            drag: drag,
            isUpright: false,
            onStart: onDragStart,
            pick: (_, {required isTouch}) => HeldCard(
              id: card.instanceId,
              targets: hints.attackTargetsByAttacker[card.instanceId],
            ),
            onEnd: () => onDropAttack(card.instanceId),
            child: hoverable,
          )
        : hoverable;

    if (!active.isViewerMainPhase) return wrappedSource;
    return _CardDropTarget(
      active: active,
      catalog: catalog,
      hints: hints,
      card: card,
      isOwn: isBottom,
      held: heldOver == card.instanceId ? held : 0,
      isHeldByTouch: isHeldByTouch,
      onWheel: isBottom
          ? (event) => onWheel(event, card: card.instanceId)
          : null,
      onGive: (amount) => onGiveEnergy(card.instanceId, amount),
      child: wrappedSource,
    );
  }

  /// Whether [card] is a Character that can attack nothing in the turn of its
  /// player. In the other turn, it matters only who can block.
  bool _cannotAttack(CardInstance card, CardDefinition def) {
    final projected = active.projectedState;
    if (def.type != .character || projected.activePlayer != board.seat) {
      return false;
    }
    final foe = projected.boardOf(board.seat.opponent);
    return !projected.canAttack(card, catalog) ||
        ![foe.leader, ...foe.characters].any(
          (target) => projected.canBeAttacked(target, catalog, attacker: card),
        );
  }

  /// Why a card is highlighted, in the order of [_isCardHighlighted].
  CardCue _cueFor(CardInstance card) {
    if (isMakingRoom) return .target;
    final projected = active.projectedState;
    if (projected.pendingPrompt != null) return .target;
    if (projected.battle?.step == .block) return .block;
    if (board.seat != projected.viewer.seat) return .target;
    return active.attachingEnergy ? .charge : .attack;
  }

  /// Whether the player has to choose cards of this board, so that the others
  /// step back.
  bool get _isChoosing {
    if (!active.isInteractive) return false;
    if (isMakingRoom || active.attachingEnergy) return isBottom;
    return askedOf(active) is SelectTargetsPrompt ||
        isBottom &&
            active.isViewerDefending &&
            active.projectedState.battle?.step == .block ||
        !isBottom && _attackerId != null;
  }

  /// The card whose target is being chosen, by a tap or by dragging.
  String? get _attackerId =>
      drag.attack?.id ?? active.selectedAttackerInstanceId;

  bool _isCardHighlighted(CardInstance card, TableLegalHints hints) {
    if (!active.isInteractive) return false;
    if (isMakingRoom) return isBottom && board.characters.contains(card);
    final projected = active.projectedState;
    final viewerSeat = projected.viewer.seat;
    if (viewerSeat == null) return false;
    if (projected.pendingPrompt
        case VisiblePrompt(:final SelectTargetsPrompt prompt)
        when prompt.player == viewerSeat) {
      return tappedOn(active) != null &&
          hints.promptTargetIds.contains(card.instanceId);
    }
    final battle = projected.battle;
    if (battle != null &&
        battle.step == .block &&
        battle.defenderSeat == viewerSeat &&
        board.seat == viewerSeat) {
      return hints.blockerIds.contains(card.instanceId);
    }
    if (active.attachingEnergy && board.seat == viewerSeat) {
      return hints.energyTargetIds.contains(card.instanceId);
    }
    if (_attackerId case final attackerId? when board.seat != viewerSeat) {
      return hints.attackTargetsByAttacker[attackerId]?.contains(
            card.instanceId,
          ) ??
          false;
    }
    if (active.isViewerMainPhase && board.seat == viewerSeat) {
      // While a card is dragged, only what is about that one lights up.
      if (drag.held case final held?) {
        return held.isAttack && held.id == card.instanceId;
      }
      return hints.attackTargetsByAttacker.containsKey(card.instanceId);
    }
    return false;
  }
}

/// Lights up the place where a card comes to lie that is being dragged, and
/// more so if letting go would play it.
class const _LandingMark({
  required final String name,
  required final bool isShown,
  required final bool isOver,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // Always the same widgets, so that the ones below stay what they are.
    return DecoratedBox(
      key: ValueKey('corsair_landing_$name'),
      position: .foreground,
      decoration: !isShown
          ? const BoxDecoration()
          : BoxDecoration(
              color: colors.ember.withValues(alpha: isOver ? 0.16 : 0),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: colors.ember.withValues(alpha: isOver ? 1 : 0.6),
                width: isOver ? 4 : 2,
              ),
            ),
      child: child,
    );
  }
}

class _ZoneSlotSwitcher extends StatelessWidget {
  const _ZoneSlotSwitcher({required this.size, required this.child});

  /// How large [child] is. What it replaces can have another size, if the room
  /// for the table changed at the same time, and must not push the rest away.
  final Size size;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return SizedBox.fromSize(
      size: size,
      child: AnimatedSwitcher(
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 200),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1).animate(anim),
            child: child,
          ),
        ),
        layoutBuilder: (current, previous) => Stack(
          clipBehavior: .none,
          children: [
            for (final child in [...previous, ?current])
              OverflowBox(
                key: child.key,
                maxWidth: double.infinity,
                maxHeight: double.infinity,
                child: child,
              ),
          ],
        ),
        child: child,
      ),
    );
  }
}

/// What the own [card] would be with each amount of Energy that it can get.
List<EnergyStep> energyStepsFor(
  TableActive active,
  CardCatalog catalog,
  CardInstance card,
) => energySteps(
  active.projectedState,
  catalog,
  seat: active.bottomSeat,
  card: card,
  targets:
      hintsOf(active, catalog).attackTargetsByAttacker[card.instanceId] ??
      const {},
);

/// A card on the board on which Energy can be dropped if it is an own one. It
/// fills up to the pointer, or only shows its new power if the player already
/// holds a certain amount with a mouse.
class const _CardDropTarget({
  required final TableActive active,
  required final CardCatalog catalog,
  required final TableLegalHints hints,
  required final CardInstance card,
  required final bool isOwn,

  /// How much Energy the player holds over this card.
  required final int held,

  /// Whether a finger holds it. What it holds is drawn above it, where it would
  /// cover the new power on the card.
  required final bool isHeldByTouch,

  /// The wheel of the mouse was turned over this card.
  required final ValueChanged<PointerScrollEvent>? onWheel,

  /// Energy was let go over this card.
  required final ValueChanged<int> onGive,
  required final Widget child,
}) extends StatefulWidget {
  @override
  State<_CardDropTarget> createState() => _CardDropTargetState();
}

class _CardDropTargetState extends State<_CardDropTarget> {
  /// How much Energy the card gets if it is let go now.
  int? _amount;

  bool get _canGet =>
      widget.isOwn &&
      widget.hints.energyTargetIds.contains(widget.card.instanceId);

  void _move(DragTargetDetails<EnergyTokenDrag> details) {
    if (!_canGet) return;
    final box = context.findRenderObject()! as RenderBox;
    final most = widget.active.bottomBoard.activeEnergy;
    final fromBelow =
        1 - box.globalToLocal(details.offset).dy / box.size.height;
    final amount = (fromBelow * most)
        .ceil()
        .clamp(1, math.max(1, most))
        .toInt();
    if (amount != _amount) setState(() => _amount = amount);
  }

  void _drop(DragTargetDetails<EnergyTokenDrag> details) {
    final amount = math.min(
      _amount ?? 1,
      math.max(1, widget.active.bottomBoard.activeEnergy),
    );
    setState(() => _amount = null);
    widget.onGive(amount);
  }

  @override
  Widget build(BuildContext context) =>
      WheelListener(onWheel: widget.onWheel, child: _target());

  Widget _target() => DragTarget<EnergyTokenDrag>(
    onWillAcceptWithDetails: (_) => _canGet,
    onMove: _move,
    onLeave: (_) => setState(() => _amount = null),
    onAcceptWithDetails: _drop,
    builder: (context, candidate, _) {
      if (candidate.isEmpty && widget.held == 0) return widget.child;
      final most = widget.active.bottomBoard.activeEnergy;
      return Stack(
        clipBehavior: .none,
        children: [
          DecoratedBox(
            position: .foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.colors.brand, width: 3),
            ),
            child: widget.child,
          ),
          // How much it is was chosen at the pool already.
          if (_amount == null &&
              widget.held > 0 &&
              !widget.isHeldByTouch &&
              most > 0)
            Positioned.fill(
              child: EnergyResult(
                step: energyStepsFor(
                  widget.active,
                  widget.catalog,
                  widget.card,
                )[math.min(widget.held, most) - 1],
              ),
            )
          else if (_amount ?? (widget.held > 0 ? widget.held : null)
              case final amount? when most > 0)
            Positioned.fill(
              child: EnergyFill(
                steps: energyStepsFor(
                  widget.active,
                  widget.catalog,
                  widget.card,
                ),
                // It may have become less since the pointer moved.
                amount: math.min(amount, most),
                words: widget.catalog.words,
              ),
            ),
        ],
      );
    },
  );
}
