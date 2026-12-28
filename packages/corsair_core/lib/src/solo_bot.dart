import 'dart:math' show max, min;

import 'ability.dart';
import 'bot_style.dart';
import 'card_catalog.dart';
import 'game_engine.dart';
import 'game_state.dart';
import 'hindrance.dart';
import 'lethal_math.dart';
import 'match_rules.dart';
import 'planning_bot.dart';

part 'bot/abilities.dart';
part 'bot/attacks.dart';
part 'bot/battle.dart';
part 'bot/plays.dart';
part 'bot/prompts.dart';
part 'bot/targets.dart';
part 'bot/void_moves.dart';

/// Difficulty tier controlling [SoloBot] decision quality and search budget.
enum BotDifficulty {
  novice,
  standard,
  tactical,

  /// Plays its moves through to the end of the turn before it chooses. See
  /// [PlanningBot].
  planning;

  /// Parses a [BotDifficulty] case-insensitively from [name].
  static BotDifficulty fromName(String name) {
    final normalized = name.trim().toLowerCase();
    for (final value in values) {
      if (value.name == normalized) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'difficulty', 'Unknown BotDifficulty.');
  }
}

/// Deterministic AI opponent for offline solo matches and soak tests.
///
/// Every chosen [GameAction] is selected from [GameEngine.legalActions] so the
/// bot never emits an illegal move.
class const SoloBot(
  final CardCatalog catalog, {
  final BotDifficulty difficulty = .standard,

  /// How long it thinks at [BotDifficulty.planning]. A match against a person
  /// has time for more guesses than the many matches of a simulation.
  final PlanningEffort effort = const PlanningEffort(guesses: 6),

  /// What it cares about at [BotDifficulty.planning], or `null` for what the
  /// card pack says.
  final PlanningWeights? weights,

  /// What it likes at [BotDifficulty.planning]. The others have no numbers to
  /// tell which moves are about as good, so they play the same with each style.
  final BotStyle style = .balanced,
}) {
  /// Hard cap on [GameEngine.applyAction] calls per tactical decision.
  static const int maxLookaheadEvals = 24;

  static const String _redactedCardIdBase = 'SYS-REDACTED-000';

  static final Expando<(CardCatalog, String)> _searchCatalogCache = Expando();

  /// Selects the best legal [GameAction] for [seat] in [state].
  GameAction chooseAction(GameState state, PlayerSeat seat) =>
      chooseFrom(GameEngine(catalog).legalActions(state, seat), state, seat);

  /// [chooseAction], with what the bot thinks of the other moves. Only
  /// [BotDifficulty.planning] compares any.
  PlannedMove decide(GameState state, PlayerSeat seat) =>
      difficulty == .planning
      ? _planner.decide(state, seat)
      : PlannedMove([chooseAction(state, seat)], const [0]);

  /// Kept between moves, because getting a network ready for the cards of a
  /// match takes about as long as thinking about one move. It remembers nothing
  /// else, so the same state still gives the same move.
  PlanningBot get _planner => _planners[this] ??= PlanningBot(
    catalog,
    effort: effort,
    weights: weights ?? catalog.manifest.bot ?? const PlanningWeights(),
    style: style,
  );

  static final Expando<PlanningBot> _planners = Expando();

  /// [chooseAction] for a caller that already has the [legal] actions.
  GameAction chooseFrom(
    List<GameAction> legal,
    GameState state,
    PlayerSeat seat,
  ) {
    if (legal.isEmpty) {
      throw StateError(
        'No legal actions available for ${seat.name} in phase ${state.phase.name}.',
      );
    }

    return switch (difficulty) {
      .novice => _chooseNoviceAction(
        state,
        seat,
        withoutVoid(legal, state, seat),
      ),
      // It gives Energy to one that is too weak, if it sees that attack.
      .standard => _chooseStandardAction(
        state,
        seat,
        withoutVoid(legal, state, seat, attacksToo: false),
      ),
      .tactical => _chooseTacticalAction(
        state,
        seat,
        withoutWaste(legal, state, seat),
      ),
      .planning => _planner.chooseAction(state, seat),
    };
  }

  GameAction _chooseStandardAction(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final prompt = state.pendingPrompt;
    if (prompt != null) {
      return _choosePromptAction(state, seat, prompt, legal);
    }

    final battle = state.battle;
    if (battle != null) {
      return _chooseBattleAction(state, seat, battle, legal);
    }

    return _chooseMainPhaseAction(state, seat, legal);
  }

  /// The next step to win with the attacks of this turn, or `null` if they are
  /// not likely enough to win.
  GameAction? chooseLethal(
    GameState state,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final plan = lethalPlanOf(state, seat);
    if (plan == null || plan.chance < _likelyLethal) {
      return null;
    }
    final attacks = {
      for (final action in legal)
        if (action is DeclareAttackAction &&
            action.targetInstanceId ==
                state.boardOf(seat.opponent).leader.instanceId)
          action.attackerInstanceId: action,
    };
    final attaches = {
      for (final action in legal)
        if (action is AttachEnergyAction) action.targetInstanceId: action,
    };
    // One attack after the other, the weakest first to draw out Counters.
    final ready = preparedAttacker(state, seat);
    final order = plan.energy.keys.toList()
      ..sort((a, b) {
        if (a == ready || b == ready) {
          return a == b ? 0 : (a == ready ? -1 : 1);
        }
        final byPower = _powerOf(state, a).compareTo(_powerOf(state, b));
        return byPower != 0 ? byPower : a.compareTo(b);
      });
    for (final id in order) {
      final move = plan.energy[id]! > 0 ? attaches[id] : attacks[id];
      if (move != null) {
        return move;
      }
    }
    return null;
  }

  /// How [seat] can win in this turn with attacks, and how likely.
  ///
  /// It knows the deck list of the opponent, as [PlanningBot] does, but not
  /// where the cards are: the hand is any part of those that are not in sight.
  /// So the same table gives the same plan with any cards in the hand.
  LethalPlan? lethalPlanOf(GameState state, PlayerSeat seat) {
    // During a choice, cards may be nowhere: see [_unseenCounters].
    if (state.pendingPrompt != null) {
      return null;
    }
    final opp = state.boardOf(seat.opponent);
    // Mostly there are too few attackers, and that is quick to see.
    final board = state.boardOf(seat);
    if (2 * (board.characters.length + 1) <= opp.life.length) {
      return null;
    }
    final attackers = lethalAttackersOf(state, seat, catalog);
    final blockers = opp.characters
        .where((card) => state.canBlock(card, catalog))
        .length;
    if (attackers.fold(0, (sum, attacker) => sum + attacker.damage) <=
        opp.life.length) {
      return null;
    }
    return LethalMath(
      leaderPower: state.effectivePower(seat.opponent, opp.leader, catalog),
      life: opp.life.length,
      blockers: blockers,
      cards: opp.hand.length + opp.life.length,
      counters: _unseenCounters(state, opp),
      attachedPower: catalog.rules.attachedPower,
      tieHits: catalog.rules.tieHits,
    ).planOf(attackers, board.activeEnergy);
  }

  /// Whether nothing about the Character of [play] can change the attacks of
  /// this turn, so that it is as good after them.
  bool canPlayAfterAttacks(GameState state, PlayCardAction play) {
    if (state.turnNumber < catalog.rules.firstAttackTurn ||
        catalog.rules.attacksWhenPlayed) {
      return false;
    }
    final card = state
        .boardOf(state.activePlayer)
        .hand
        .where((card) => card.instanceId == play.handInstanceId)
        .firstOrNull;
    if (card == null) {
      return false;
    }
    final def = catalog.require(card.cardId);
    return def.type == .character &&
        !def.hasKeyword(.rush) &&
        def.abilities.every(
          (ability) => switch (ability.trigger) {
            .onPlay =>
              ability.effects.every(_isOnlyAboutCards) &&
                  !ability.costs.any((cost) => cost is ReturnEnergyCost),
            .whenAttacking ||
            .onBlock ||
            .onKO ||
            .counter ||
            .lifeTrigger ||
            .onOpponentAttack ||
            .onAttacked ||
            .endOfTurn ||
            .endOfOpponentTurn => ability.orTrigger != .onPlay,
            _ => false,
          },
        );
  }

  /// [legal] without the moves that only waste something: a Counter that can't
  /// stop the attack, or stopping halfway to one that can, an Event without its
  /// effect, and Energy that leads to no attack and no ability. Also left out
  /// are attacks with a Blocker that the player needs to survive, a block that
  /// loses the match, and letting the last attack through that a Blocker stops
  /// for free.
  ///
  /// A bot that thinks anew before each move needs this. It may otherwise pay
  /// for a plan, and then follow another one.
  List<GameAction> withoutWaste(
    List<GameAction> legal,
    GameState state,
    PlayerSeat seat,
  ) {
    if (state.pendingPrompt case final prompt?) {
      return switch (prompt) {
        ConfirmAbilityPrompt(:final trigger)
            when trigger.trigger == .onPlay &&
                catalog.require(trigger.sourceCardId).type == .event &&
                legal.contains(const ConfirmAbilityAction(use: true)) =>
          const [ConfirmAbilityAction(use: true)],
        SelectTargetsPrompt() => withoutVoid(legal, state, seat),
        _ => legal,
      };
    }
    if (state.battle case final battle?) {
      return battle.defenderSeat != seat
          ? legal
          : switch (battle.step) {
              .counter => _usefulCounters(legal, state, seat, battle),
              .block => _freeBlocks(
                withoutVoid(legal, state, seat),
                state,
                seat,
                battle,
              ),
              _ => legal,
            };
    }
    if (state.activePlayer != seat) {
      return legal;
    }
    final useful = withoutVoid(legal, state, seat);
    final ready = preparedAttacker(state, seat);
    final canHit =
        ready != null &&
        useful.any(
          (action) =>
              action is DeclareAttackAction &&
              action.attackerInstanceId == ready &&
              _powerOf(state, action.targetInstanceId) <=
                  _powerOf(state, ready),
        );
    final kept = {
      if (_holdsBack(state, seat) &&
          (lethalPlanOf(state, seat)?.chance ?? 0) < _likelyLethal)
        for (final card in state.boardOf(seat).characters)
          if (card.instanceId != ready && state.canBlock(card, catalog))
            card.instanceId,
    };
    final last = _lastWithSpare(useful, state, seat);
    return [
      for (final action in useful)
        if (switch (action) {
          EndMainPhaseAction() => !canHit,
          DeclareAttackAction(:final attackerInstanceId)
              when attackerInstanceId == last =>
            false,
          DeclareAttackAction(:final attackerInstanceId) =>
            canHit
                ? attackerInstanceId == ready
                : !kept.contains(attackerInstanceId),
          AttachEnergyAction(:final targetInstanceId) =>
            (!canHit || targetInstanceId == ready) &&
                !kept.contains(targetInstanceId) &&
                _canUseEnergy(state, seat, targetInstanceId),
          _ => true,
        })
          action,
    ];
  }

  /// [legal] without what does nothing: an Event or an ability without an
  /// effect, an attack that is too weak to hit, and a target that loses or
  /// gains nothing if another one does. Such attacks stay if not [attacksToo].
  /// A block that loses the match is left out as well.
  List<GameAction> withoutVoid(
    List<GameAction> legal,
    GameState state,
    PlayerSeat seat, {
    bool attacksToo = true,
  }) {
    if (state.pendingPrompt case final SelectTargetsPrompt prompt) {
      return _withoutVoidTargets(legal, state, seat, prompt);
    }
    if (state.pendingPrompt == null && state.battle?.step == .block) {
      return _withoutLosingBlocks(legal, state, seat);
    }
    if (state.pendingPrompt != null ||
        state.battle != null ||
        state.activePlayer != seat) {
      return legal;
    }
    return [
      for (final action in legal)
        if (switch (action) {
          PlayCardAction(:final handInstanceId) => !_isVoidPlay(
            state,
            seat,
            handInstanceId,
          ),
          ActivateAbilityAction() => !_isVoidAbility(state, seat, action),
          DeclareAttackAction() =>
            !attacksToo || !_isVoidAttack(state, seat, action),
          _ => true,
        })
          action,
    ];
  }

  /// The moves of [legal] that a network without rules of thumb chooses from:
  /// all but to concede, and to use a free ability that changes nothing. Such
  /// an ability can be used without end, so a bot could be stuck with it.
  List<GameAction> freeMoves(
    List<GameAction> legal,
    GameState state,
    PlayerSeat seat,
  ) => [
    for (final action in legal)
      if (switch (action) {
        ConcedeAction() => false,
        ActivateAbilityAction(:final sourceInstanceId, :final abilityId) =>
          !_isFreeAbility(state, sourceInstanceId, abilityId) ||
              !_isVoidAbility(state, seat, action),
        _ => true,
      })
        action,
  ];

  bool _isFreeAbility(GameState state, String cardInstanceId, String id) {
    final (_, card) = state.findInPlay(cardInstanceId)!;
    final ability = catalog
        .require(card.cardId)
        .abilities
        .firstWhere((ability) => ability.id == id);
    return ability.costs.isEmpty && !ability.oncePerTurn;
  }

  /// The card of [seat] that has Energy for an attack that it has not made.
  String? preparedAttacker(GameState state, PlayerSeat seat) {
    final board = state.boardOf(seat);
    for (final card in [board.leader, ...board.characters]) {
      if (card.attachedEnergy > 0 && _canAttackThisTurn(state, card)) {
        return card.instanceId;
      }
    }
    return null;
  }

  int _ni(GameState s, int n) => (s.sequence + s.turnNumber).abs() % n;

  GameAction _chooseNoviceAction(
    GameState s,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final seed = s.sequence + s.turnNumber;
    if (s.pendingPrompt != null) return legal[_ni(s, legal.length)];
    if (s.battle case final b?) {
      if (b.step == .block) {
        final blk = legal
            .whereType<DeclareBlockerAction>()
            .where((a) => a.blockerInstanceId != null)
            .toList();
        return (blk.isNotEmpty && seed.isEven)
            ? blk[_ni(s, blk.length)]
            : (_findDeclineBlock(legal) ?? legal.last);
      }
      if (b.step == .counter) {
        // Deliberately skips counter power/waste optimization.
        final cnt = legal.whereType<PlayCounterCardAction>().toList();
        return (cnt.isNotEmpty && seed % 3 == 0)
            ? cnt[_ni(s, cnt.length)]
            : (_findPassCounter(legal) ?? legal.last);
      }
      return legal.last;
    }
    for (final list in [
      legal.whereType<PlayCardAction>().toList(),
      if (s.turnNumber >= catalog.rules.firstAttackTurn)
        legal.whereType<AttachEnergyAction>().toList(),
      legal.whereType<DeclareAttackAction>().toList(),
    ]) {
      if (list.isNotEmpty) return list[_ni(s, list.length)];
    }
    return legal.whereType<EndMainPhaseAction>().firstOrNull ?? legal.last;
  }

  /// A bounded look ahead, without a look at hidden cards.
  GameAction _chooseTacticalAction(
    GameState s,
    PlayerSeat seat,
    List<GameAction> legal,
  ) {
    final (cat, rid) = _searchCatalogFor(catalog);
    final ctx = _TacticalCtx(
      SoloBot(cat),
      GameEngine(cat, writesLog: false),
      rid,
      seat,
    );
    final r = ctx.redact(s);
    if (s.pendingPrompt case final p?) return ctx.prompt(s, r, p, legal);
    if (s.battle case final b?) return ctx.battle(r, b, legal);
    // Not the redacted state, because that has lost the deck list, which the
    // bot may know. See [_unseenCounters].
    return chooseLethal(s, seat, legal) ?? ctx.main(r, legal);
  }

  (CardCatalog, String) _searchCatalogFor(CardCatalog base) {
    if (_searchCatalogCache[base] case final hit?) return hit;
    var n = 0;
    while (base['$_redactedCardIdBase$n'] != null) {
      n++;
    }
    final id = '$_redactedCardIdBase$n';
    final hidden = CardDefinition(
      id: id,
      name: 'Hidden',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 0,
    );
    return _searchCatalogCache[base] = (base.withHidden(hidden), id);
  }
}

class _TacticalCtx {
  _TacticalCtx(this.bot, this.engine, this.rid, this.seat);

  /// Below every score. Not `-1 << 30`, which is a large positive number in
  /// JavaScript, so that the web app would find no move good enough.
  static const _lowest = -1000000000;
  static const _lifeCurve = [0, 22000, 34000, 43000, 49500, 54500];
  static const _kwBonus = <CardKeyword, int>{
    .doubleAttack: 2600,
    .banish: 2000,
    .evasive: 1800,
    .steadfast: 1500,
    .rushCharacters: 300,
    .attacksActive: 1200,
    .drawsAttacks: 800,
    .battleProof: 2000,
    .effectProof: 1500,
    .koProof: 1000,
    .restProof: 500,
    .cannotAttack: -2200,
    .cannotBlock: -300,
    .cannotBeRested: -2200,
    .silenced: -1500,
    .paysToAttack: -1500,
  };

  /// Those that count here. It asks for them very often.
  late final _bonuses = [
    for (final MapEntry(key: keyword, :value) in _kwBonus.entries)
      if (catalog.keywordsInUse.contains(keyword)) (keyword, value),
  ];
  final SoloBot bot;
  final GameEngine engine;
  final String rid;
  final PlayerSeat seat;
  int rem = SoloBot.maxLookaheadEvals;
  CardCatalog get catalog => bot.catalog;
  bool _take() => rem > 0 && (--rem >= 0);

  GameState redact(GameState s) {
    CardInstance hide(CardInstance c) =>
        CardInstance(instanceId: c.instanceId, cardId: rid);
    PlayerBoardState rb(PlayerBoardState b, bool hideH) => b.copyWith(
      hand: hideH ? [for (final c in b.hand) hide(c)] : b.hand,
      life: [
        for (final c in b.life)
          if (c.faceUp) c else hide(c),
      ],
      deck: [for (final c in b.deck) hide(c)],
    );
    return s.copyWith(
      p1: rb(s.p1, seat != .p1),
      p2: rb(s.p2, seat != .p2),
      rngState: 0,
      log: const [],
    );
  }

  GameAction prompt(
    GameState raw,
    GameState r,
    PendingPrompt p,
    List<GameAction> legal,
  ) => switch (p) {
    ChooseTurnOrderPrompt() => bot._chooseTurnOrder(raw, seat, legal),
    MulliganPrompt() => bot._chooseMulligan(raw, seat, legal),
    ConfirmAbilityPrompt(:final trigger) => bot._chooseToUse(r, seat, trigger),
    // As many as possible or none needs no look ahead.
    final ChooseOptionPrompt choice
        when choice.howMany ||
            (bot._guess(r, choice) ?? bot._keptRested(r, seat, choice)) !=
                null =>
      bot._chooseOption(r, seat, choice),
    ChooseOptionPrompt() =>
      _pick(r, _uniq(legal, 8), _lowest, battle: false) ??
          bot._chooseOption(r, seat, p),
    ArrangeCardsPrompt() => bot._chooseArrangement(r, seat, p, legal),
    LifeTriggerPrompt(:final lifeCard) => bot._chooseLifeTrigger(
      r,
      seat,
      lifeCard,
      legal,
    ),
    final SelectFromRevealedPrompt prompt => bot._chooseRevealedCard(
      r,
      seat,
      prompt,
      legal,
    ),
    SelectTargetsPrompt() => _targets(r, p, legal),
  };

  GameAction _targets(
    GameState s,
    SelectTargetsPrompt p,
    List<GameAction> legal,
  ) {
    if (p.pendingEffect
        case DrawThenTrashEffect() ||
            MoveCardsEffect(target: TargetFilter(zone: .hand))) {
      final hand = {for (final c in s.boardOf(seat).hand) c.instanceId: c};
      int val(SelectTargetsAction x) => x.targetInstanceIds.fold<int>(
        0,
        (sum, id) => sum + (hand[id] == null ? 0 : _handVal(hand[id]!)),
      );
      return legal.whereType<SelectTargetsAction>().reduce(
        (a, b) => val(b) < val(a) ? b : a,
      );
    }
    if (legal.length == 1) return legal.first;
    final fb = bot._chooseTargets(s, seat, p, legal);
    // [_eval] takes about the same off for each card that is rested or gets such
    // a keyword, whatever it could do, so [Hindrance] knows better.
    final leavesItToHindrance = switch (p.pendingEffect) {
      RestTargetEffect() => true,
      GrantKeywordEffect(:final keyword) =>
        keyword.hinders && keyword != .staysRested,
      _ => false,
    };
    if (leavesItToHindrance) return fb;
    return _pick(s, _uniq([fb, ...legal], 8), _lowest, battle: false) ?? fb;
  }

  GameAction battle(GameState s, ActiveBattle b, List<GameAction> legal) {
    if (b.step == .block) {
      final dec = bot._findDeclineBlock(legal);
      return _pick(
            s,
            _uniq([?dec, ...legal.whereType<DeclareBlockerAction>()], 12),
            _lowest,
            battle: true,
          ) ??
          dec ??
          legal.last;
    }
    if (b.step != .counter) return legal.last;
    final pass = bot._findPassCounter(legal);
    final atk = s.findInPlay(b.attackerInstanceId);
    final tgt = s.findInPlay(b.targetInstanceId);
    if (atk == null || tgt == null) return pass ?? legal.last;
    final need =
        s.effectivePower(b.attackerSeat, atk.$2, catalog) -
        s.effectivePower(b.defenderSeat, tgt.$2, catalog) +
        1;
    if (need <= 0) return pass ?? legal.last;
    final hand = {for (final c in s.boardOf(seat).hand) c.instanceId: c};
    final singles = <(GameAction, int)>[];
    for (final a in legal.whereType<PlayCounterCardAction>()) {
      final card = hand[a.handInstanceId];
      if (card == null) continue;
      final d = catalog.require(card.cardId);
      final counter = s.counterOf(card, catalog);
      final bonus = counter > 0 || d.type != .event
          ? counter
          : bot._counterEventPowerBonus(d, battle: (s, b, card.instanceId));
      if (bonus >= need) singles.add((a, -bonus));
    }
    if (singles.isEmpty) return bot._chooseCounter(s, seat, b, legal);
    return _pick(s, [?pass, ..._rank(singles, 7)], _lowest, battle: true) ??
        pass ??
        legal.last;
  }

  GameAction main(GameState s, List<GameAction> legal) {
    final base = _eval(s);
    final b = s.boardOf(seat);
    final play = _pick(s, _playCands(s, legal), base, battle: false);
    final waits = play is PlayCardAction && bot.canPlayAfterAttacks(s, play);
    if (play != null && !waits) return play;
    final spare =
        b.activeEnergy - (waits ? bot._energyForWaiting(s, seat, legal) : 0);
    final post = bot._chooseBestAbility(
      s,
      seat,
      legal,
      prePlayOnly: false,
      spareEnergy: waits ? spare : null,
    );
    if (post != null && _pick(s, [post], base, battle: false) != null) {
      return post;
    }
    if (s.turnNumber >= catalog.rules.firstAttackTurn && spare > 0) {
      final cands = _uniq([
        ?bot._chooseBestEnergyAttach(s, seat, legal),
        for (final a in legal.whereType<AttachEnergyAction>())
          if (a.amount == 1 && s.findInPlay(a.targetInstanceId) != null) a,
      ], 8);
      // One attack after the other, so that the rest of the Energy stays open.
      final ready = bot.preparedAttacker(s, seat);
      final att = _pick(
        s,
        [
          for (final a in cands)
            if (ready == null ||
                a is AttachEnergyAction && a.targetInstanceId == ready)
              a,
        ],
        base,
        battle: false,
      );
      if (att != null) return att;
      if (ready != null) {
        final own = [
          for (final a in _attackCands(s, legal))
            if (a is DeclareAttackAction && a.attackerInstanceId == ready) a,
        ];
        final atk = _pick(
          s,
          own,
          _eval(s, readyBonus: false),
          battle: true,
          readyBonus: false,
        );
        // Its Energy would be wasted without the attack.
        if (atk ?? own.firstOrNull case final a?) return a;
        final other = _pick(s, cands, base, battle: false);
        if (other != null) return other;
      }
    }
    // Exclude readiness bonuses so attacking is not penalized for resting.
    final atk = _pick(
      s,
      _attackCands(s, legal),
      _eval(s, readyBonus: false),
      battle: true,
      readyBonus: false,
    );
    return atk ??
        play ??
        legal.whereType<EndMainPhaseAction>().firstOrNull ??
        legal.last;
  }

  List<GameAction> _playCands(GameState s, List<GameAction> legal) {
    final b = s.boardOf(seat);
    final opp = s.boardOf(seat.opponent);
    final hand = {for (final c in b.hand) c.instanceId: c};
    final oppLP = s.effectivePower(seat.opponent, opp.leader, catalog);
    final lethal =
        opp.life.isEmpty &&
        s.turnNumber >= catalog.rules.firstAttackTurn &&
        [b.leader, ...b.characters].any(
          (c) =>
              bot._canAttackThisTurn(s, c) &&
              s.effectivePower(seat, c, catalog) +
                      b.activeEnergy * catalog.rules.attachedPower >=
                  oppLP,
        );
    final ranked = <(GameAction, int)>[
      if (bot._chooseBestAbility(s, seat, legal, prePlayOnly: true)
          case final p?)
        (p, 20000),
      if (bot._chooseBestCardPlay(s, seat, legal) case final best?)
        (best, 19000),
    ];
    for (final a in legal.whereType<PlayCardAction>()) {
      final c = hand[a.handInstanceId];
      if (c == null) continue;
      final d = catalog.require(c.cardId);
      final op = bot._onPlayOf(s, seat, d);
      if ((d.type == .stage && b.stage != null) ||
          (d.type == .event &&
              (op.isEmpty ||
                  !bot._isAbilityWorthActivating(s, seat, c, op.first))) ||
          (lethal &&
              d.type == .character &&
              !catalog.rules.attacksWhenPlayed &&
              !d.hasKeyword(.rush) &&
              op.isEmpty)) {
        continue;
      }
      ranked.add((a, (d.cost ?? 0) * 1000 + (d.power ?? 0) ~/ 20));
    }
    return _rank(ranked, 8);
  }

  List<GameAction> _attackCands(GameState s, List<GameAction> legal) {
    final opp = s.boardOf(seat.opponent);
    final ranked = <(GameAction, int)>[
      if (bot._chooseBestAttack(s, seat, legal) case final b?) (b, 1000000),
    ];
    bool? keepsBlockers;
    for (final a in legal.whereType<DeclareAttackAction>()) {
      final atk = s.findInPlay(a.attackerInstanceId);
      final tgt = s.findInPlay(a.targetInstanceId);
      if (atk == null || tgt == null) continue;
      if (s.canBlock(atk.$2, catalog) &&
          (keepsBlockers ??= bot._holdsBack(s, seat))) {
        continue;
      }
      final atkP = s.effectivePower(seat, atk.$2, catalog);
      final tgtP = s.effectivePower(seat.opponent, tgt.$2, catalog);
      if (atkP < tgtP) continue;
      final isL = tgt.$2.instanceId == opp.leader.instanceId;
      ranked.add((
        a,
        isL ? (opp.life.isEmpty ? 500000 + atkP : 10000 + atkP) : 15000 + tgtP,
      ));
    }
    return _rank(ranked, 8);
  }

  GameAction? _pick(
    GameState s,
    List<GameAction> cands,
    int floor, {
    required bool battle,
    bool readyBonus = true,
  }) {
    GameAction? best;
    var bestScore = floor;
    for (final a in cands) {
      if (rem < (battle ? 3 : 1)) break;
      final after = _sim(s, a, battle: battle);
      if (after == null) continue;
      final sc = _eval(after, readyBonus: readyBonus);
      if (sc > bestScore) {
        bestScore = sc;
        best = a;
      }
    }
    return best;
  }

  GameState? _sim(GameState s, GameAction action, {required bool battle}) {
    if (!_take()) return null;
    GameState step(GameState st, PlayerSeat w, GameAction a) =>
        engine.applyAction(st, w, a).valueOrNull ?? st;
    final first = engine.applyAction(s, seat, action).valueOrNull;
    if (first == null || first.isGameOver) return first;
    var cur = first;
    // One choice of targets, and those that come before it: whether to use the
    // ability, what to pay, and which card to play.
    var more = true;
    while (more) {
      final p = cur.pendingPrompt;
      if (p?.player != seat && p is! ConfirmAbilityPrompt) break;
      switch (p) {
        case ConfirmAbilityPrompt(:final player, :final trigger) when _take():
          cur = step(cur, player, bot._chooseToUse(cur, player, trigger));
        case final ChooseOptionPrompt choice when _take():
          cur = step(cur, seat, bot._chooseOption(cur, seat, choice));
        case final ArrangeCardsPrompt arrange when _take():
          final all = engine.legalActions(cur, seat);
          cur = step(
            cur,
            seat,
            bot._chooseArrangement(cur, seat, arrange, all),
          );
        case SelectTargetsPrompt(:final pendingEffect) when _take():
          more =
              pendingEffect is MoveCardsEffect ||
              pendingEffect is ReturnEnergyEffect ||
              pendingEffect is RevealFromHandEffect ||
              pendingEffect is UseLifeTriggerEffect ||
              pendingEffect is AttachEnergyEffect ||
              pendingEffect is ActivateEventEffect ||
              pendingEffect is PlayCardEffect;
          final pl = engine.legalActions(cur, seat);
          if (pl.isNotEmpty) {
            cur = step(cur, seat, bot._chooseTargets(cur, seat, p, pl));
          }
        case _:
          more = false;
      }
    }
    if (!battle || cur.isGameOver || cur.battle == null) return cur;
    final b = cur.battle!;
    if (b.step == .block && _take()) {
      final dl = bot.withoutVoid(
        engine.legalActions(cur, b.defenderSeat),
        cur,
        b.defenderSeat,
      );
      final pick = b.defenderSeat == seat
          ? bot._findDeclineBlock(dl)
          : bot._chooseBlocker(cur, b.defenderSeat, b, dl);
      if (pick != null) cur = step(cur, b.defenderSeat, pick);
    }
    if (!cur.isGameOver && cur.battle?.step == .counter && _take()) {
      cur = step(cur, cur.battle!.defenderSeat, const PassCounterStepAction());
    }
    return cur;
  }

  int _eval(GameState s, {bool readyBonus = true}) {
    if (s.isGameOver) return s.winner == seat ? 1000000 : -1000000;
    final self = s.boardOf(seat);
    final opp = s.boardOf(seat.opponent);
    final selfLP = s.effectivePower(seat, self.leader, catalog);
    final oppLP = s.effectivePower(seat.opponent, opp.leader, catalog);
    final minR = opp.characters.where((c) => c.rested).fold<int>(oppLP, (m, c) {
      final p = s.effectivePower(seat.opponent, c, catalog);
      return p < m ? p : m;
    });
    int unit(PlayerSeat o, CardInstance c, bool isL) {
      bool kw(CardKeyword k) => s.hasKeyword(c, k, catalog);
      final d = catalog.require(c.cardId);
      final p = s.effectivePower(o, c, catalog);
      final lp = o == seat ? oppLP : selfLP;
      final mr = o == seat ? minR : selfLP;
      var v = isL ? 0 : 2000 + s.effectiveCost(c, catalog) * 450 + p ~/ 2;
      if (!isL) {
        if (c.rested) v -= 350;
        if (kw(.blocker)) {
          final life = s.boardOf(o).life.length;
          v += (life <= 3 ? 2800 : 1700) + (c.rested ? 0 : 700);
        }
        for (final (keyword, bonus) in _bonuses) {
          if (kw(keyword)) v += bonus;
        }
        if (c.rested && kw(.staysRested)) v -= 1500;
        if (kw(.rush) && c.turnPlayed == s.turnNumber && !c.rested) v += 1400;
      }
      final ready =
          readyBonus &&
          o == s.activePlayer &&
          !c.rested &&
          s.turnNumber >= catalog.rules.firstAttackTurn;
      if (ready && (isL || !s.waitsToAttack(c, catalog))) {
        v +=
            (isL ? 1000 : 600) +
            (p >= lp
                ? (isL ? 2600 : 2200) + (p >= lp + 2000 ? 1300 : 0)
                : (p >= mr ? 1500 : 0));
        if (d.abilities.any(
          (a) => a.energyRequired > 0 && c.attachedEnergy >= a.energyRequired,
        )) {
          v += 3200;
        }
      }
      return v;
    }

    var score =
        _lifeVal(self.life.length) -
        _lifeVal(opp.life.length) +
        self.hand.fold<int>(0, (t, c) => t + _handVal(c)) -
        opp.hand.length * 2800 +
        unit(seat, self.leader, true) -
        unit(opp.seat, opp.leader, true) +
        ((self.stage != null ? 1 : 0) - (opp.stage != null ? 1 : 0)) * 1800 +
        ((self.totalEnergy - self.energyDeck) -
                (opp.totalEnergy - opp.energyDeck)) *
            900;
    var ready = bot._canAttackThisTurn(s, self.leader) ? 1 : 0;
    for (final c in self.characters) {
      score += unit(seat, c, false);
      if (bot._canAttackThisTurn(s, c)) ready++;
    }
    var oppBlk = 0;
    for (final c in opp.characters) {
      score -= unit(opp.seat, c, false);
      if (s.canBlock(c, catalog)) oppBlk++;
    }
    if (ready > 0 && oppBlk == 0 && opp.characters.isNotEmpty) score += 400;
    if (self.life.length <= 3 && self.activeEnergy > 0 && opp.life.isNotEmpty) {
      for (final c in self.hand) {
        if (c.cardId == rid) continue;
        final d = catalog.require(c.cardId);
        if (d.type == .event &&
            bot._counterEventPowerBonus(d) > 0 &&
            s.effectiveCost(c, catalog) <= self.activeEnergy) {
          score += 900;
          break;
        }
      }
    }
    for (final m in s.keywordModifiers) {
      final isMine = m.targetInstanceId == self.leader.instanceId;
      score += switch (m.keyword) {
        .energyStaysRested => (isMine ? -1300 : 1300) * (m.count ?? 0),
        .noOnPlay => isMine ? -2600 : 2600,
        _ => 0,
      };
    }
    // An attack that has its price is not paid yet.
    if (s.pendingPrompt
        case SelectTargetsPrompt(
          abilityId: CardAbility.idOfRules,
          :final player,
          :final minTargets,
          pendingEffect: MoveCardsEffect(),
        )
        when player == seat) {
      score -= minTargets * 2800;
    }
    if (s.pendingPrompt is SelectFromRevealedPrompt &&
        s.pendingPrompt!.player == seat) {
      score += 2200;
    }
    // It was only taken where it is worth what it has cost.
    if (s.nextTurnOf == seat) score += 30000;
    if (opp.life.isEmpty && ready > oppBlk) score += 18000;
    if (self.life.isEmpty && oppBlk == 0) score -= 6000;
    if (self.deck.length <= 3) score -= (4 - self.deck.length) * 15000;
    return score;
  }

  int _lifeVal(int life) => life <= 0
      ? 0
      : (life < _lifeCurve.length
            ? _lifeCurve[life]
            : 54500 + (life - 5) * 4000);
  int _handVal(CardInstance c) => c.cardId == rid
      ? 2800
      : 2400 +
            (catalog.require(c.cardId).counter >= 2000
                ? 1400
                : (catalog.require(c.cardId).counter >= 1000 ? 700 : 0));
  List<GameAction> _rank(List<(GameAction, int)> r, int lim) => _uniq([
    for (final e in r..sort((a, b) => b.$2.compareTo(a.$2))) e.$1,
  ], lim);
  List<GameAction> _uniq(List<GameAction> xs, int lim) {
    final out = <GameAction>[];
    for (final x in xs) {
      if (!out.contains(x) && (out..add(x)).length >= lim) break;
    }
    return out;
  }
}
