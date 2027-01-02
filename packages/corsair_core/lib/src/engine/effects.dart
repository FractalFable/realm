part of '../game_engine.dart';

/// What the effects of abilities do, step by step.
extension _Effects on GameEngine {
  /// Does [effects] one after the other, and writes down what each has done.
  GameState _executeEffectQueue(
    GameState state, {
    required PlayerSeat controller,
    required String sourceInstanceId,
    required String abilityId,
    required List<EffectStep> effects,
  }) => _writer.catchUp(
    _runEffects(
      state,
      controller: controller,
      sourceInstanceId: sourceInstanceId,
      abilityId: abilityId,
      effects: effects,
    ),
    actor: controller,
    sourceInstanceId: sourceInstanceId,
    abilityId: abilityId,
  );

  GameState _runEffects(
    GameState state, {
    required PlayerSeat controller,
    required String sourceInstanceId,
    required String abilityId,
    required List<EffectStep> effects,
  }) {
    var next = state;
    GameState resolve(List<EffectStep> effects) => _executeEffectQueue(
      next,
      controller: controller,
      sourceInstanceId: sourceInstanceId,
      abilityId: abilityId,
      effects: effects,
    );
    for (var i = 0; i < effects.length; i++) {
      if (next.isGameOver) {
        return next;
      }
      final step = effects[i];
      next = _writer.catchUp(
        next,
        actor: controller,
        sourceInstanceId: sourceInstanceId,
        abilityId: abilityId,
      );
      void note(String why) {
        if (!writesLog) {
          return;
        }
        if (_findCard(next, sourceInstanceId) case (_, final card)?) {
          _note(next, card.cardId, abilityId, '${step.toJson()['kind']}: $why');
        }
      }

      if (_isForbidden(next, controller, sourceInstanceId, step)) {
        note('an earlier effect forbids it');
        if (_startsToMove(step)) {
          next = next.copyWith(moved: 0);
        }
        continue;
      }
      final remaining = effects.sublist(i + 1);
      // A Character lies on the table before the effect goes on. Of several,
      // each has a spot before the first one is asked about.
      if (next.placesAtOnce &&
          !(step is PlayCardEffect && step.chosenId != null)) {
        while (next.unplaced.isNotEmpty) {
          next = _askForSpot(
            next,
            then: _later(next, controller, sourceInstanceId, abilityId, [
              step,
              ...remaining,
            ]),
          );
          if (next.pendingPrompt != null) return next;
        }
      }
      GameState ask(
        Map<String, List<EffectStep>> options, {
        PlayerSeat? player,
        bool howMany = false,
        String? targetId,
      }) => next.copyWith(
        pendingPrompt: ChooseOptionPrompt(
          player: player ?? controller,
          controller: controller,
          sourceInstanceId: sourceInstanceId,
          abilityId: abilityId,
          labels: options.keys.toList(),
          options: options.values.toList(),
          remainingEffects: remaining,
          howMany: howMany,
          targetId: targetId,
        ),
      );
      GameState askHowMany(CountedEffect step, int most) => ask(
        {
          for (var n = most; n > 0; n--) _amountOf(step, n): [step.exactly(n)],
          _amountOf(step, 0): const [],
        },
        howMany: true,
        targetId: switch (step) {
          AttachEnergyEffect(:final targetId) => targetId,
          _ => null,
        },
      );

      if (_startsToMove(step)) {
        // Only an amount that is about the step before still needs that.
        final before = next;
        next = next.copyWith(moved: 0);
        if (switch (step) {
              DrawCardsEffect(:final per?) ||
              DrawThenTrashEffect(:final per?) => per,
              _ => null,
            }
            case final per?) {
          final times = _timesOf(before, controller, per, sourceInstanceId);
          return resolve([
            switch (step) {
              DrawCardsEffect() => step.counted(times),
              DrawThenTrashEffect() => step.counted(times),
              _ => step,
            },
            ...remaining,
          ]);
        }
      }
      if (step is CountedEffect && step.upTo) {
        if (_mostOf(next, controller, step) case final most? when most > 0) {
          return askHowMany(step, most);
        }
      }
      switch (step) {
        case DrawCardsEffect(:final owner):
          final seat = owner == .self ? controller : controller.opponent;
          next = _drawCards(
            next,
            seat,
            step.countWith(next.boardOf(seat).hand.length),
            effectOf: controller,
          );
        case TrashDownToEffect(:final count, :final life, :final owner):
          final b = next.boardOf(
            owner == .self ? controller : controller.opponent,
          );
          final over = (life ? b.life : b.hand).length - count;
          if (over < 1) {
            continue;
          }
          return resolve([
            if (life)
              TrashTopLifeEffect(targetOwner: owner, count: over)
            else
              MoveCardsEffect(
                target: TargetFilter(owner: owner, zone: .hand),
                to: .trash,
                minTargets: over,
                maxTargets: over,
                byOpponent: owner == .opponent,
              ),
            ...remaining,
          ]);
        case AddEnergyEffect(:final count, :final active, :final owner):
          final seat = owner == .self ? controller : controller.opponent;
          final b = next.boardOf(seat);
          final added = count > b.energyDeck ? b.energyDeck : count;
          next = next.withBoard(
            seat,
            b.copyWith(
              energyDeck: b.energyDeck - added,
              activeEnergy: active ? b.activeEnergy + added : b.activeEnergy,
              restedEnergy: active ? b.restedEnergy : b.restedEnergy + added,
            ),
          );
        case TrashTopLifeEffect(:final targetOwner, :final count):
          final targetSeat = targetOwner == .self
              ? controller
              : controller.opponent;
          final b = next.boardOf(targetSeat);
          final actual = count > b.life.length ? b.life.length : count;
          final before = next;
          if (actual > 0) {
            next = next.withBoard(
              targetSeat,
              b.copyWith(
                life: b.life.sublist(actual),
                trash: [...b.trash, ..._faceDown(b.life.sublist(0, actual))],
              ),
            );
            next = next.copyWith(moved: actual);
            next = _reactToLifeLost(
              before,
              next,
              b.life.sublist(0, actual),
              effectOf: controller,
            );
          }
        case RecoverLifeFromDeckEffect(:final count):
          final b = next.boardOf(controller);
          final actual = count > b.deck.length ? b.deck.length : count;
          if (actual > 0) {
            final added = b.deck.sublist(0, actual);
            final remDeck = b.deck.sublist(actual);
            next = next.withBoard(
              controller,
              b.copyWith(deck: remDeck, life: [...added, ...b.life]),
            );
            if (_isDeckOut(next, controller)) {
              return _deckOut(next, controller);
            }
          }
        case SearchTopDeckEffect(:final lookCount, :final filter, :final play):
          final b = next.boardOf(controller);
          final actual = min(lookCount ?? b.deck.length, b.deck.length);
          final revealed = [
            ...b.deck.take(actual),
            // They stay there until they are taken.
            if (step.orTrash)
              for (final card in b.trash)
                if (next.matchesFilter(
                  controller,
                  card,
                  filter,
                  catalog,
                  sourceInstanceId: sourceInstanceId,
                ))
                  card,
          ];
          if (revealed.isEmpty) {
            return resolve([...step.ifNone, ...remaining]);
          }
          final remDeck = b.deck.sublist(actual);
          if (step.reveal) {
            next = _logRevealed(next, controller, sourceInstanceId, revealed);
          }
          final eligible = [
            for (final card in revealed)
              if ((!play ||
                      _canPutIntoPlay(
                        next,
                        controller,
                        card,
                        fromHand: false,
                      )) &&
                  next.matchesFilter(
                    controller,
                    card,
                    filter,
                    catalog,
                    sourceInstanceId: sourceInstanceId,
                  ))
                card.instanceId,
          ];
          next = next
              .withBoard(controller, b.copyWith(deck: remDeck))
              .copyWith(
                pendingPrompt: SelectFromRevealedPrompt(
                  player: controller,
                  sourceInstanceId: sourceInstanceId,
                  abilityId: abilityId,
                  revealedCards: revealed,
                  eligibleInstanceIds: eligible,
                  picksLeft: step.maxPicks,
                  differentNames: filter.differentNames,
                  room: play && _rules.fullBoard != .replace
                      ? _rules.maxCharacters - b.characters.length
                      : null,
                  search: step,
                  remainingEffects: remaining,
                ),
              );
          return next;
        case RevealTopDeckEffect(life: true, :final filter, :final effects):
          final top = next.boardOf(controller).life.firstOrNull;
          if (top == null) {
            continue;
          }
          next = _logRevealed(next, controller, sourceInstanceId, [top]);
          if (next.matchesFilter(
            controller,
            top,
            filter,
            catalog,
            sourceInstanceId: sourceInstanceId,
          )) {
            return resolve([
              ..._withChosen(next, effects, [top.instanceId]),
              ...remaining,
            ]);
          }
        case RevealTopDeckEffect(:final filter, :final to, :final revealedId):
          final b = next.boardOf(controller);
          if (revealedId != null) {
            final card = b.deck
                .where((card) => card.instanceId == revealedId)
                .firstOrNull;
            if (card != null && to != null) {
              next = next.withBoard(
                controller,
                _put(
                  b.copyWith(deck: [...b.deck]..remove(card)),
                  card,
                  to,
                  wasShown: true,
                ),
              );
              if (_isDeckOut(next, controller)) {
                return _deckOut(next, controller);
              }
            }
            continue;
          }
          final top = b.deck.firstOrNull;
          if (top == null) {
            continue;
          }
          next = _logRevealed(next, controller, sourceInstanceId, [top]);
          if (next.matchesFilter(
            controller,
            top,
            filter,
            catalog,
            sourceInstanceId: sourceInstanceId,
          )) {
            return resolve([
              ..._withChosen(next, step.effects, [top.instanceId]),
              RevealTopDeckEffect(
                filter: filter,
                to: to,
                revealedId: top.instanceId,
              ),
              ...remaining,
            ]);
          }
        case GuessTopDeckEffect(:final owner, :final effects, :final cost):
          final seat = owner == .self ? controller : controller.opponent;
          final top = next.boardOf(seat).deck.firstOrNull;
          if (top == null) {
            continue;
          }
          if (cost == null) {
            return ask({
              for (final cost in catalog.costs)
                'Cost $cost': [step.guessing(cost)],
            });
          }
          next = _logRevealed(next, seat, sourceInstanceId, [top]);
          if (catalog.of(top).cost == cost) {
            return resolve([...effects, ...remaining]);
          }
        case ArrangeCardsEffect(atBottom: true, :final count?, :final owner):
          final seat = owner == .self ? controller : controller.opponent;
          final deck = next.boardOf(seat).deck;
          return next.copyWith(
            pendingPrompt: ArrangeCardsPrompt(
              player: seat,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              owner: seat,
              life: false,
              cards: deck.sublist(deck.length - count),
              toBottom: false,
              atBottom: true,
              remainingEffects: remaining,
            ),
          );
        case ArrangeCardsEffect(:final among?, :final owner):
          final seat = owner == .self ? controller : controller.opponent;
          final cards = [
            ...next
                .boardOf(seat)
                .deck
                .takeWhile((card) => among.contains(card.instanceId)),
          ];
          if (cards.isEmpty) {
            continue;
          }
          return next.copyWith(
            pendingPrompt: ArrangeCardsPrompt(
              player: step.byOpponent ? controller.opponent : controller,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              owner: seat,
              life: false,
              cards: cards,
              toBottom: true,
              remainingEffects: remaining,
            ),
          );
        case ArrangeCardsEffect(:final count, :final life, :final owner):
          List<CardInstance> pile(PlayerSeat seat) =>
              life ? next.boardOf(seat).life : next.boardOf(seat).deck;
          if (owner == .any) {
            final name = life ? catalog.words.life : 'Deck';
            final options = {
              if (pile(controller).isNotEmpty)
                'Your $name': [ArrangeCardsEffect(count: count, life: life)],
              if (pile(controller.opponent).isNotEmpty)
                "Opponent's $name": [
                  ArrangeCardsEffect(
                    count: count,
                    life: life,
                    owner: .opponent,
                  ),
                ],
            };
            if (options.isEmpty) {
              continue;
            }
            return ask({...options, 'None': const []});
          }
          final seat = owner == .self ? controller : controller.opponent;
          final cards = pile(seat).take(count ?? pile(seat).length).toList();
          if (cards.isEmpty) {
            continue;
          }
          return next.copyWith(
            pendingPrompt: ArrangeCardsPrompt(
              player: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              owner: seat,
              life: life,
              cards: cards,
              toBottom: count != null && !step.staysOnTop,
              firstToDeck: step.firstToDeck,
              remainingEffects: remaining,
            ),
          );
        case KoAllEffect(:final target):
          final targets = next.findTargets(
            controller,
            target,
            catalog,
            sourceInstanceId: sourceInstanceId,
          );
          final reached = [
            for (final id in targets)
              if (next.findInPlay(id) case (final owner, final card)
                  when !next.resists(
                    owner,
                    card,
                    step,
                    controller,
                    catalog,
                    sourceInstanceId: sourceInstanceId,
                  ))
                id,
          ];
          final removal = _removal(
            next,
            controller: controller,
            sourceInstanceId: sourceInstanceId,
            abilityId: abilityId,
            effect: KoTargetEffect(target: target),
            targetIds: reached,
            remaining: remaining,
          );
          if (_offerInstead(next, removal) case final waiting?) {
            return waiting;
          }
          next = _koCharactersBatch(
            next,
            reached,
            savedBy: .steadfast,
            effectOf: controller,
          );
          next = next.copyWith(
            moved: reached.where((id) => next.findInPlay(id) == null).length,
          );
        case PlayFromTrashEffect(
          :final maxCost,
          :final requiredTrait,
          :final requiredColor,
        ):
          final b = next.boardOf(controller);
          if (b.characters.length >= _rules.maxCharacters) {
            continue;
          }
          final filter = TargetFilter(
            owner: .self,
            zone: .trash,
            cardTypes: const {.character},
            maxCost: maxCost,
            requiredTrait: requiredTrait,
            requiredColor: requiredColor,
          );
          final candidates = [
            for (final id in next.findTargets(
              controller,
              filter,
              catalog,
              sourceInstanceId: sourceInstanceId,
            ))
              if (_findCard(next, id) case (_, final card)?
                  when next.mayPlay(controller, card, catalog, fromHand: false))
                id,
          ];
          if (candidates.isEmpty) {
            continue;
          }
          if (candidates.length == 1 &&
              _rules.takesOnlyTarget &&
              !_asksAlways(next, controller, filter)) {
            next = _applyTargetedEffect(
              next,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              effect: step,
              targetIds: candidates,
            );
            continue;
          }
          return next.copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              candidateInstanceIds: candidates,
              minTargets: 0,
              maxTargets: 1,
              pendingEffect: step,
              remainingEffects: remaining,
            ),
          );
        case DrawThenTrashEffect(:final drawCount, :final trashCount):
          if (!_isForbidden(
            next,
            controller,
            sourceInstanceId,
            DrawCardsEffect(drawCount),
          )) {
            next = _drawCards(
              next,
              controller,
              drawCount,
              effectOf: controller,
            );
          }
          if (next.isGameOver) {
            return next;
          }
          final hand = next.boardOf(controller).hand;
          final actualTrash = trashCount > hand.length
              ? hand.length
              : trashCount;
          if (actualTrash <= 0) {
            continue;
          }
          return next.copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              candidateInstanceIds: [for (final c in hand) c.instanceId],
              minTargets: actualTrash,
              maxTargets: actualTrash,
              pendingEffect: step,
              remainingEffects: remaining,
            ),
          );
        case RestEnergyCardsEffect(:final count, orMore: true):
          return next.copyWith(
            pendingPrompt: ChooseOptionPrompt(
              player: controller,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              labels: [
                for (
                  var n = count;
                  n <= next.boardOf(controller).activeEnergy;
                  n++
                )
                  'Rest $n ${catalog.words.energy}',
              ],
              options: [
                for (
                  var n = count;
                  n <= next.boardOf(controller).activeEnergy;
                  n++
                )
                  [
                    RestEnergyCardsEffect(count: n, owner: .self),
                    ...withPaid(remaining, n),
                  ],
              ],
            ),
          );
        case RestEnergyCardsEffect(:final count, :final owner):
          final seat = owner == .self ? controller : controller.opponent;
          final b = next.boardOf(seat);
          final turned = min(count, b.activeEnergy);
          next = next.withBoard(
            seat,
            b.copyWith(
              activeEnergy: b.activeEnergy - turned,
              restedEnergy: b.restedEnergy + turned,
            ),
          );
        case RestTargetEffect(
          :final target,
          :final minTargets,
          :final maxTargets,
          orEnergy: true,
        ):
          final cards = _candidates(
            next,
            controller,
            step,
            sourceInstanceId,
          ).length;
          final energy = next
              .boardOf(target.owner == .self ? controller : controller.opponent)
              .activeEnergy;
          // First how many of them are Energy, and then the cards.
          final options = {
            for (
              var n = max(0, min(minTargets - cards, energy));
              n <= min(maxTargets, energy);
              n++
            )
              'Rest ${n == 0 ? 'no' : n} ${catalog.words.energy}': [
                if (n > 0) RestEnergyCardsEffect(count: n, owner: target.owner),
                if (n < maxTargets)
                  RestTargetEffect(
                    target: target,
                    minTargets: max(0, minTargets - n),
                    maxTargets: maxTargets - n,
                  ),
              ],
          };
          return options.length == 1
              ? resolve([...options.values.single, ...remaining])
              : ask(options);
        case GrantKeywordEffect(
          :final target,
          :final minTargets,
          :final maxTargets,
          :final duration,
          orEnergy: true,
        ):
          final cards = _candidates(
            next,
            controller,
            step,
            sourceInstanceId,
          ).length;
          final energy = next.energyToKeep(
            target.owner == .self ? controller : controller.opponent,
          );
          final options = {
            for (
              var n = max(0, min(minTargets - cards, energy));
              n <= min(maxTargets, energy);
              n++
            )
              '${n == 0 ? 'No' : n} ${catalog.words.energy}': [
                if (n > 0)
                  GrantKeywordEffect(
                    target: TargetFilter(owner: target.owner, zone: .leader),
                    keyword: .energyStaysRested,
                    duration: duration,
                    minTargets: 1,
                    count: n,
                  ),
                if (n < maxTargets)
                  GrantKeywordEffect(
                    target: target,
                    keyword: .staysRested,
                    duration: duration,
                    minTargets: max(0, minTargets - n),
                    maxTargets: maxTargets - n,
                  ),
              ],
          };
          return options.length == 1
              ? resolve([...options.values.single, ...remaining])
              : ask(options);
        case ReturnEnergyEffect(:final owner, downToOpponent: true):
          final seat = owner == .self ? controller : controller.opponent;
          int there(PlayerSeat seat) =>
              next.boardOf(seat).totalEnergy - next.boardOf(seat).energyDeck;
          return resolve([
            ReturnEnergyEffect(
              max(0, there(seat) - there(seat.opponent)),
              owner: owner,
            ),
            ...remaining,
          ]);
        case TrashFaceUpLifeEffect():
          final board = next.boardOf(controller);
          final trashed = [
            for (final card in board.life)
              if (card.faceUp) card,
          ];
          if (trashed.isEmpty) {
            continue;
          }
          final before = next;
          next = next
              .withBoard(
                controller,
                board.copyWith(
                  life: [
                    for (final card in board.life)
                      if (!card.faceUp) card,
                  ],
                  trash: [...board.trash, ..._faceDown(trashed)],
                ),
              )
              .copyWith(moved: trashed.length);
          next = _reactToLifeLost(before, next, trashed, effectOf: controller);
        case ReturnEnergyEffect(:final amount, :final owner, orMore: true):
          final seat = owner == .self ? controller : controller.opponent;
          final b = next.boardOf(seat);
          final options = {
            for (var n = amount; n <= b.totalEnergy - b.energyDeck; n++)
              'Return ${n == 0 ? 'no' : n} ${catalog.words.energy}': [
                ReturnEnergyEffect(n, owner: owner),
              ],
          };
          if (options.length > 1) {
            return ask(options, player: seat);
          }
          return resolve([
            ReturnEnergyEffect(amount, owner: owner),
            ...remaining,
          ]);
        case ReturnEnergyEffect(
          :final amount,
          :final owner,
          :final activeOnly,
          :final returned,
        ):
          final seat = owner == .self ? controller : controller.opponent;
          final detaches = step.detaches;
          final sources = _energySources(
            next,
            seat,
            activeOnly: activeOnly,
            attachedOnly: detaches,
          );
          if (amount <= 0 || sources.isEmpty) {
            if (!detaches) {
              next = _reactToEnergy(next, seat, returned, effectOf: controller);
            }
            continue;
          }
          final rest = ReturnEnergyEffect(
            amount - 1,
            owner: owner,
            activeOnly: activeOnly,
            returned: returned + 1,
            detaches: detaches,
          );
          final b = next.boardOf(seat);
          final there = detaches
              ? _attachedOn(b)
              : b.totalEnergy - b.energyDeck;
          // All of it goes, or it is all the same.
          if (sources.length == 1 || amount >= there) {
            next = _returnEnergy(next, seat, sources.first, detaches: detaches);
            return resolve([rest, ...remaining]);
          }
          return next.copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: seat,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              candidateInstanceIds: sources,
              minTargets: 1,
              maxTargets: 1,
              pendingEffect: step,
              remainingEffects: [rest, ...remaining],
            ),
          );
        case AttachEnergyEffect(targetId: null, :final count):
          List<String> reached(int count) =>
              _attachTargets(next, controller, step, sourceInstanceId, count);
          final targets = switch (reached(step.upTo ? 1 : count)) {
            [] => reached(1),
            final enough => enough,
          };
          if (targets.isEmpty) {
            continue;
          }
          if (targets.length == 1 &&
              !_asksAlways(next, controller, step.target) &&
              (step.minTargets == 1 ||
                  _rules.takesOnlyTarget ||
                  step.target.chosenIds != null)) {
            final chosen = step.to(targets.single);
            return step.upTo
                ? askHowMany(
                    chosen,
                    min(count, _attachable(next, step, targets.single)),
                  )
                : resolve([chosen, ...remaining]);
          }
          return next.copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              candidateInstanceIds: targets,
              minTargets: step.minTargets,
              maxTargets: 1,
              pendingEffect: step,
              remainingEffects: remaining,
            ),
          );
        case AttachEnergyEffect(:final targetId?, :final count):
          final available = _attachable(next, step, targetId);
          // The player could already say none, by choosing no card.
          if (step.upTo && min(count, available) > 1) {
            return askHowMany(step, min(count, available));
          }
          if (available == 0 || count == 0) {
            if (step.isRest) {
              next = _reactToAttached(next, targetId, effectOf: controller);
            }
            continue;
          }
          final seat = next.findInPlay(targetId)!.$1;
          final b = next.boardOf(seat);
          if (step.from != .attachedEnergy) {
            final n = min(count, available);
            final rested = switch (step.from) {
              .restedEnergy => n,
              .activeEnergy => 0,
              _ when seat == controller => min(n, b.restedEnergy),
              _ => max(0, n - b.activeEnergy),
            };
            next = next.withBoard(
              seat,
              b.copyWith(
                restedEnergy: b.restedEnergy - rested,
                activeEnergy: b.activeEnergy - (n - rested),
              ),
            );
            next = _attached(next, controller, seat, targetId, n);
            next = _reactToAttached(next, targetId, effectOf: controller);
            continue;
          }
          final givers = [
            for (final card in [b.leader, ...b.characters])
              if (card.attachedEnergy > 0 && card.instanceId != targetId)
                card.instanceId,
          ];
          final giver =
              step.sourceId ??
              (givers.length == 1 || step.minTargets == 1 && available <= count
                  ? givers.first
                  : null);
          if (giver == null) {
            return next.copyWith(
              pendingPrompt: SelectTargetsPrompt(
                player: controller,
                sourceInstanceId: sourceInstanceId,
                abilityId: abilityId,
                candidateInstanceIds: givers,
                minTargets: step.minTargets,
                maxTargets: 1,
                pendingEffect: step,
                remainingEffects: remaining,
              ),
            );
          }
          next = _updateInPlayCard(
            next,
            seat,
            giver,
            (card) => card.copyWith(attachedEnergy: card.attachedEnergy - 1),
          );
          next = _attached(next, controller, seat, targetId, 1);
          return resolve([
            step.to(targetId, count: count - 1, isRest: true),
            ...remaining,
          ]);
        case TurnLifeEffect(:final count, :final faceUp, orBottom: true):
          final ends = _turnable(
            next.boardOf(controller),
            count,
            faceUp: faceUp,
            orBottom: true,
          );
          if (ends.length == 1) {
            next = _turnLife(
              next,
              controller,
              count,
              faceUp: faceUp,
              bottom: ends.single,
            );
          } else if (ends.length > 1) {
            final life = catalog.words.life;
            return ask({
              for (final bottom in ends)
                '${bottom ? 'Bottom' : 'Top'} of $life': [
                  TurnLifeEffect(
                    faceUp: faceUp,
                    count: count,
                    fromBottom: bottom,
                  ),
                ],
            });
          }
        case TurnLifeEffect(:final count, :final all, :final faceUp):
          final life = next.boardOf(controller).life.length;
          next = _turnLife(
            next,
            controller,
            all ? life : count,
            faceUp: faceUp,
            bottom: step.fromBottom,
          );
        case ModifyPowerEffect(:final per?, isPerTarget: false) ||
            ModifyCostEffect(:final per?):
          final times = _timesOf(next, controller, per, sourceInstanceId);
          if (times > 0) {
            return resolve([
              switch (step) {
                ModifyPowerEffect() => step.counted(times),
                ModifyCostEffect() => step.counted(times),
                _ => step,
              },
              ...remaining,
            ]);
          }
        case SetBasePowerEffect(sameAs: _?):
          final power = next.basePowerOf(
            controller,
            step,
            catalog,
            sourceInstanceId: sourceInstanceId,
          );
          if (power != null) {
            return resolve([step.at(power), ...remaining]);
          }
        case ForbidEffect(
          :final what,
          :final filter,
          :final cardTypes,
          :final duration,
          :final fromHand,
        ):
          next = next.copyWith(
            restrictions: [
              ...next.restrictions,
              Restriction(
                what: what,
                filter: filter,
                cardTypes: cardTypes,
                duration: duration,
                sourceSeat: controller,
                fromHand: fromHand,
              ),
            ],
          );
        case CardRuleEffect() || ModifyCounterEffect():
          break;
        case DealDamageEffect(:final owner, :final count):
          final seat = owner == .self ? controller : controller.opponent;
          if (!step.isCertain) {
            final waiting = _offerInstead(
              next,
              _damage(
                next,
                seat,
                controller: controller,
                sourceInstanceId: sourceInstanceId,
                abilityId: abilityId,
                effect: step,
                remaining: remaining,
              ),
            );
            if (waiting != null) {
              return waiting;
            }
          }
          final board = next.boardOf(seat);
          final top = board.life.firstOrNull;
          if (top == null) {
            return _finishMatch(
              next,
              winner: seat.opponent,
              reason: .zeroLifeDamage,
              actor: controller,
              message:
                  '${seat.name.toUpperCase()} took damage at 0 ${catalog.words.life}!',
            );
          }
          final to = _handFromLife(next, seat, top);
          final hasTrigger = catalog
              .require(top.cardId)
              .abilitiesFor(.lifeTrigger)
              .isNotEmpty;
          final without = board.copyWith(life: board.life.sublist(1));
          final before = next;
          next = _appendLog(
            next.withBoard(seat, hasTrigger ? without : _put(without, top, to)),
            actor: seat,
            type: hasTrigger ? 'lifeTriggerRevealed' : 'lifeTaken',
            kind: 'damage',
            sourceInstanceId: sourceInstanceId,
            targetInstanceIds: [board.leader.instanceId],
            message: hasTrigger
                ? '${seat.name.toUpperCase()} took 1 ${catalog.words.life} '
                      'and may use its [${catalog.words.trigger}].'
                : '${seat.name.toUpperCase()} took 1 ${catalog.words.life} '
                      'into ${_nameOf(to)}'
                      '${to == .hand ? '' : ': ${catalog.of(top).nameWithId}'}.',
            hidden: hasTrigger || to == .hand
                ? '${seat.name.toUpperCase()} took 1 ${catalog.words.life}: '
                      '${catalog.of(top).nameWithId}.'
                : null,
            hiddenFor: seat,
            explained: {top.instanceId},
          );
          next = _reactToLifeLost(before, next, [top], effectOf: controller);
          final more = [if (count > 1) step.certain(count - 1), ...remaining];
          if (!hasTrigger) {
            if (to == .hand) {
              next = _reactToLifeInHand(next, seat, effectOf: controller);
            }
            next = _reactToDamage(next, seat, effectOf: controller);
            return resolve(more);
          }
          return next.copyWith(
            pendingPrompt: LifeTriggerPrompt(
              player: seat,
              lifeCard: top,
              effectOf: controller,
            ),
            // The rest waits until its player has answered.
            pendingTriggers: [
              if (more.isNotEmpty)
                _later(
                  next,
                  controller,
                  sourceInstanceId,
                  abilityId,
                  more,
                ).asNext,
              ..._reactToDamage(
                next,
                seat,
                effectOf: controller,
              ).pendingTriggers,
            ],
          );
        case RevealHandEffect(
          :final owner,
          :final count,
          :final filter,
          :final effects,
        ):
          final seat = owner == .self ? controller : controller.opponent;
          var cards = next.boardOf(seat).hand;
          if (count != null) {
            final (shuffled, rng) = SeededRng(next.rngState).shuffle(cards);
            next = next.copyWith(rngState: rng.state);
            cards = shuffled.take(count).toList();
          }
          if (cards.isEmpty) {
            continue;
          }
          next = _logRevealed(
            next.withBoard(seat, next.boardOf(seat).withShown(cards)),
            seat,
            sourceInstanceId,
            cards,
          );
          if (filter != null &&
              cards.any(
                (card) => next.matchesFilter(
                  seat,
                  card,
                  filter,
                  catalog,
                  sourceInstanceId: sourceInstanceId,
                ),
              )) {
            return resolve([...effects, ...remaining]);
          }
        case WinMatchEffect():
          final source = _findCard(next, sourceInstanceId)?.$2.cardId;
          final by = source == null
              ? ''
              : ' by ${catalog.require(source).nameWithId}';
          return _finishMatch(
            next,
            winner: controller,
            reason: .effect,
            actor: controller,
            message: '${controller.name.toUpperCase()} won the match$by!',
          );
        case ExtraTurnEffect():
          // After a turn of the opponent, the next one is the controller's
          // anyway, so that must not take an extra turn away.
          if (controller == next.activePlayer) {
            next = _appendLog(
              next.copyWith(nextTurnOf: controller),
              actor: controller,
              type: 'extraTurn',
              kind: 'turn',
              sourceInstanceId: sourceInstanceId,
              message:
                  '${controller.name.toUpperCase()} takes another turn after '
                  'this one.',
            );
          }
        case PutOffEffect(:final effects, :final at):
          final later = _later(
            next,
            controller,
            sourceInstanceId,
            abilityId,
            effects,
            trigger: switch (at) {
              .atEndOfTurn => .endOfTurn,
              .atEndOfBattle => .onBattleEnd,
              .atOpponentsMain => .yourTurnAura,
            },
          );
          next = switch (at) {
            .atEndOfTurn => next.copyWith(
              atEndOfTurn: [...next.atEndOfTurn, later],
            ),
            .atOpponentsMain => next.copyWith(
              atOpponentsMain: [...next.atOpponentsMain, later],
            ),
            .atEndOfBattle => switch (next.battle) {
              final battle? => next.copyWith(
                battle: battle.copyWith(atEnd: [...battle.atEnd, later]),
              ),
              null => next,
            },
          };
        case OpponentDoesEffect(:final effects):
          return next.copyWith(
            pendingTriggers: [
              _later(
                next,
                controller.opponent,
                sourceInstanceId,
                abilityId,
                effects,
                trigger: _triggerOf(next, sourceInstanceId, abilityId),
              ).asNext,
              if (remaining.isNotEmpty)
                _later(
                  next,
                  controller,
                  sourceInstanceId,
                  abilityId,
                  remaining,
                  trigger: _triggerOf(next, sourceInstanceId, abilityId),
                ).asNext,
              ...next.pendingTriggers,
            ],
          );
        case ChooseOneEffect(:final options, :final byOpponent):
          return ask({
            for (final option in options) option.label: option.effects,
          }, player: byOpponent ? controller.opponent : controller);
        case final MayDoEffect may &&
            MayDoEffect(
              :final effects,
              :final ifDone,
              :final otherwise,
              :final byOpponent,
            ):
          bool can(EffectStep step) => _canDo(
            next,
            controller,
            sourceInstanceId,
            step,
            fully: may.isStrict,
          );
          if (may.isStrict ? !effects.every(can) : !effects.any(can)) {
            return resolve([...otherwise, ...remaining]);
          }
          return ask({
            'Yes': [...effects, ...ifDone],
            'No': otherwise,
          }, player: byOpponent ? controller.opponent : controller);
        case MoveCardsEffect(:final to, :final chosenId)
            when step.fromPile || chosenId != null:
          final owner = chosenId != null
              ? _whereChosen(next, step.target, chosenId)
              : step.target.owner == .self
              ? controller
              : controller.opponent;
          if (owner == null) {
            continue;
          }
          final b = next.boardOf(owner);
          final life = catalog.words.life;
          if (step.fromPile) {
            final isLife = step.target.zone == .life;
            final pile = isLife ? b.life : b.deck;
            if (pile.isEmpty) {
              continue;
            }
            if (step.minTargets == 0) {
              return ask({
                'Yes': [step.agreed],
                'No': const [],
              });
            }
            if (step.orBottom && pile.length > step.maxTargets) {
              final name = isLife ? life : 'the Deck';
              return ask({
                'Top of $name': [step.takenFrom(bottom: false)],
                'Bottom of $name': [step.takenFrom(bottom: true)],
              });
            }
          }
          if (to.ends case (final top, final bottom)) {
            if ((to.isLife ? b.life : b.deck).isEmpty) {
              return resolve([step.placedAt(top), ...remaining]);
            }
            final name = to.isLife ? life : 'the Deck';
            return ask(
              {
                'Top of $name': [step.placedAt(top)],
                'Bottom of $name': [step.placedAt(bottom)],
              },
              player: step.byOpponent ? controller.opponent : controller,
              targetId: chosenId,
            );
          }
          if (chosenId == null) {
            next = _movePile(next, controller, owner, step);
            if (_isDeckOut(next, owner)) {
              return _deckOut(next, owner);
            }
            continue;
          }
          final removal = _removal(
            next,
            controller: controller,
            sourceInstanceId: sourceInstanceId,
            abilityId: abilityId,
            effect: step,
            targetIds: [chosenId],
            remaining: remaining,
          );
          if (_offerInstead(next, removal) case final waiting?) {
            return waiting;
          }
          next = _applyTargetedEffect(
            next,
            controller: controller,
            sourceInstanceId: sourceInstanceId,
            abilityId: abilityId,
            effect: step,
            targetIds: [chosenId],
          );
        case SetEnergyActiveEffect(:final count):
          final b = next.boardOf(controller);
          final turned = min(count, b.restedEnergy);
          next = next.withBoard(
            controller,
            b.copyWith(
              activeEnergy: b.activeEnergy + turned,
              restedEnergy: b.restedEnergy - turned,
            ),
          );
        case ConditionalEffect(
          :final conditions,
          :final effects,
          :final otherwise,
        ):
          final holds = next.conditionsMet(
            controller,
            conditions,
            catalog,
            sourceInstanceId: sourceInstanceId,
          );
          return resolve([...holds ? effects : otherwise, ...remaining]);
        case UseAbilityEffect(:final trigger):
          final source = _findCard(next, sourceInstanceId)?.$2;
          if (source == null) {
            continue;
          }
          next = _enqueueTriggers(
            next,
            _collectCardTriggers(next, controller, source, trigger),
          );
        case PlayCardEffect(:final chosenId?, :final rested):
          final card = _findToPlay(next, controller, step, chosenId);
          final from = card == null
              ? null
              : _originOf(
                  next,
                  controller,
                  card,
                  step,
                  sourceInstanceId,
                  abilityId,
                );
          if (card == null ||
              from == null ||
              !_canPutIntoPlay(
                next,
                controller,
                card,
                fromHand: from == .hand,
              )) {
            continue;
          }
          final characters = next.boardOf(controller).characters;
          if (catalog.of(card).type == .character &&
              characters.length >= _rules.maxCharacters) {
            return next.copyWith(
              pendingPrompt: SelectTargetsPrompt(
                player: controller,
                sourceInstanceId: sourceInstanceId,
                abilityId: abilityId,
                candidateInstanceIds: [
                  for (final c in characters) c.instanceId,
                ],
                minTargets: 1,
                maxTargets: 1,
                pendingEffect: step,
                remainingEffects: [step, ...remaining],
              ),
            );
          }
          next = _playWithoutCost(
            next,
            controller,
            card,
            rested: rested,
            from: from,
            characterOf: _characterBehind(next, sourceInstanceId, abilityId),
          );
        case TargetedEffect(:final maxTargets):
          var candidates = _candidates(
            next,
            controller,
            step,
            sourceInstanceId,
          );
          if (step is PlayCardEffect) {
            candidates = _playable(
              next,
              controller,
              candidates,
              step,
              sourceInstanceId,
              abilityId,
            );
          }
          if (candidates.isEmpty) {
            note('no card fits');
            if (step is PayOrMoreEffect) {
              return resolve(withPaid(remaining, 0));
            }
            continue;
          }
          List<String>? byChance;
          if (step is MoveCardsEffect && step.byChance) {
            final (shuffled, rng) = SeededRng(next.rngState)
                .shuffle(candidates);
            next = next.copyWith(rngState: rng.state);
            byChance = shuffled.take(maxTargets).toList();
          }
          final chooser = step is MoveCardsEffect && step.byOpponent
              ? controller.opponent
              : controller;
          if (byChance ?? _withoutChoice(next, chooser, step, candidates)
              case final reached?) {
            if (step is PlayCardEffect) {
              return resolve([
                ...step.eachOf(
                  reached,
                  bind: (steps, ids) => _withChosen(next, steps, ids),
                ),
                ...remaining,
              ]);
            }
            if (_atOneEnd(next, step, reached) case final steps?) {
              return resolve([...steps, ...remaining]);
            }
            if (step is MoveCardsEffect && step.to.ends != null) {
              return resolve([...step.eachOf(reached), ...remaining]);
            }
            if (step is SwapBasePowerEffect && step.firstId == null) {
              return resolve([
                for (final id in reached.take(1)) step.from(id),
                ...remaining,
              ]);
            }
            if (step is WithTargetEffect) {
              return resolve([
                ..._withChosen(next, step.effects, reached),
                ...remaining,
              ]);
            }
            if (step is PayOrMoreEffect) {
              return resolve([
                step.cost.paidWith(reached),
                ..._withPaid(next, remaining, reached),
              ]);
            }
            next.mark?.byChance.addAll(byChance ?? const []);
            final removal = _removal(
              next,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              effect: step,
              targetIds: reached,
              remaining: remaining,
            );
            if (_offerInstead(next, removal) case final waiting?) {
              return waiting;
            }
            next = _applyTargetedEffect(
              next,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              effect: step,
              targetIds: reached,
            );
            // Nobody has picked them one after the other.
            if (byChance == null && step.target.chosenIds == null) {
              if (_toOrder(next, controller, step, reached) case final order
                  when order.isNotEmpty) {
                return resolve([...order, ...remaining]);
              }
            }
            continue;
          }
          return next.copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: chooser,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              candidateInstanceIds: candidates,
              minTargets: min(step.minTargets, candidates.length),
              maxTargets: maxTargets,
              pendingEffect: step,
              remainingEffects: remaining,
            ),
          );
        case AttachRestedEnergyEffect(
          :final target,
          :final count,
          :final allTargets,
        ):
          final b = next.boardOf(controller);
          if (b.restedEnergy <= 0) {
            continue;
          }
          final candidates = next.findTargets(
            controller,
            target,
            catalog,
            sourceInstanceId: sourceInstanceId,
          );
          if (candidates.isEmpty) {
            continue;
          }
          // The last one may get less than the others.
          final reachable = step.upTo
              ? b.restedEnergy
              : (b.restedEnergy / count).ceil();
          final wanted = allTargets
              ? candidates.length
              : min(step.maxTargets, candidates.length);
          final isSettled =
              candidates.length == 1 &&
                  _rules.takesOnlyTarget &&
                  !_asksAlways(next, controller, target) ||
              (allTargets || target.chosenIds != null) &&
                  wanted == candidates.length &&
                  (wanted == 1 || b.restedEnergy >= count * wanted);
          if (isSettled && step.upTo && candidates.length == 1) {
            return askHowMany(
              step.to(candidates.single),
              min(count, b.restedEnergy),
            );
          }
          // With "up to", a card gets none if the player leaves it out.
          if (isSettled && !step.upTo) {
            next = _applyTargetedEffect(
              next,
              controller: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              effect: step,
              targetIds: candidates,
            );
            continue;
          }
          return next.copyWith(
            pendingPrompt: SelectTargetsPrompt(
              player: controller,
              sourceInstanceId: sourceInstanceId,
              abilityId: abilityId,
              candidateInstanceIds: candidates,
              minTargets: 0,
              maxTargets: min(wanted, reachable),
              pendingEffect: step,
              remainingEffects: remaining,
            ),
          );
      }
    }

    return next;
  }

  GameState _applyTargetedEffect(
    GameState state, {
    required PlayerSeat controller,
    required String sourceInstanceId,
    required String abilityId,
    required EffectStep effect,
    required List<String> targetIds,
  }) {
    var next = _applyTo(
      state,
      controller: controller,
      sourceInstanceId: sourceInstanceId,
      abilityId: abilityId,
      effect: effect,
      targetIds: targetIds,
    );
    if (effect is MoveCardsEffect ||
        effect is KoTargetEffect ||
        effect is BounceToHandEffect ||
        effect is BottomDeckEffect ||
        effect is ReturnFromTrashEffect) {
      next = next.copyWith(
        moved:
            state.moved +
            targetIds
                .where(
                  (id) =>
                      state.findInPlay(id) == null ||
                      next.findInPlay(id) == null,
                )
                .length,
      );
    }
    return effect is KoTargetEffect
        ? next
        : _reactToLeaving(
            state,
            next,
            // Making room is a rule, not what the effect does.
            effectOf: effect is PlayCardEffect ? null : controller,
          );
  }

  GameState _applyTo(
    GameState state, {
    required PlayerSeat controller,
    required String sourceInstanceId,
    required String abilityId,
    required EffectStep effect,
    required List<String> targetIds,
  }) {
    GameState trashed(GameState next) => abilityId == _byTheRules
        ? next
        : _reactToHandTrashed(
            state,
            next,
            targetIds,
            sourceInstanceId: sourceInstanceId,
            effectOf: controller,
          );
    if (effect is KoTargetEffect) {
      return _koCharactersBatch(
        state,
        targetIds,
        // Nothing saves a card that pays a cost.
        savedBy: effect.target.onlyIds == null ? .steadfast : null,
        effectOf: controller,
      );
    }
    if (effect is ReturnFromTrashEffect) {
      return _returnCardsFromTrashToHand(state, targetIds);
    }
    if (effect is PlayFromTrashEffect) {
      return _playCharactersFromTrash(
        state,
        controller,
        targetIds,
        characterOf: _characterBehind(state, sourceInstanceId, abilityId),
      );
    }
    if (effect is DrawThenTrashEffect) {
      return trashed(_trashCardsFromHand(state, controller, targetIds));
    }
    if (effect is ReturnEnergyEffect) {
      return targetIds.fold(
        state,
        (next, id) => _returnEnergy(
          next,
          effect.owner == .self ? controller : controller.opponent,
          id,
          detaches: effect.detaches,
        ),
      );
    }
    if (effect is RevealFromHandEffect) {
      final cards = [
        for (final id in targetIds)
          if (_findCard(state, id) case (_, final card)?) card,
      ];
      final board = state.boardOf(controller);
      return _logRevealed(
        state.withBoard(
          controller,
          board.withShown(cards.where(board.hand.contains)),
        ),
        controller,
        sourceInstanceId,
        cards,
      );
    }
    if (effect is UseLifeTriggerEffect) {
      return targetIds.fold(state, _useLifeTrigger);
    }
    if (effect is MoveCardsEffect) {
      final next = _moveCards(
        state,
        targetIds,
        effect.to,
        faceUp: effect.faceUp,
      );
      return effect.to == .trash ? trashed(next) : next;
    }
    if (effect is RedirectAttackEffect) {
      final battle = state.battle;
      return battle == null || targetIds.isEmpty
          ? state
          : _appendLog(
              state.copyWith(
                // Counters were played for the card that was attacked before.
                battle: battle.copyWith(
                  targetInstanceId: targetIds.single,
                  counterPowerBonus: 0,
                ),
              ),
              actor: controller,
              type: 'attackRedirected',
              kind: 'attack',
              sourceInstanceId: sourceInstanceId,
              targetInstanceIds: targetIds,
              message:
                  '${controller.name.toUpperCase()} turned the attack to '
                  '${catalog.require(state.findInPlay(targetIds.single)!.$2.cardId).nameWithId}.',
            );
    }
    if (effect is ActivateEventEffect) {
      return targetIds.fold(
        state,
        (next, id) => _useEvent(next, controller, id),
      );
    }
    if (effect is PlayCardEffect) {
      // What was chosen makes room for the card.
      return targetIds.fold(
        state,
        (next, id) => _removeCharacterToTrash(next, controller, id),
      );
    }
    var next = state;
    for (final targetId in targetIds) {
      final found = next.findInPlay(targetId);
      if (found == null) {
        continue;
      }
      final (owner, _) = found;
      switch (effect) {
        case SwapBasePowerEffect(:final firstId, :final duration):
          final first = firstId == null ? null : next.findInPlay(firstId);
          final powers = (
            first == null ? null : next.basePower(first.$2, catalog),
            next.basePower(found.$2, catalog),
          );
          if (powers case (final one?, final two?)) {
            next = next.copyWith(
              powerModifiers: [
                ...next.powerModifiers,
                for (final (id, power) in [(firstId!, two), (targetId, one)])
                  StatModifier(
                    targetInstanceId: id,
                    delta: power,
                    duration: duration,
                    sourceSeat: controller,
                    isBase: true,
                  ),
              ],
            );
          }
        case ModifyPowerEffect(:final value, :final duration):
          final power = next.effectivePower(owner, found.$2, catalog);
          final delta = effect.isPerTarget
              ? effect.delta * (found.$2.attachedEnergy ~/ effect.per!.every)
              : effect.delta;
          next = next.copyWith(
            powerModifiers: [
              ...next.powerModifiers,
              StatModifier(
                targetInstanceId: targetId,
                delta: value == null ? delta : value - power,
                duration: duration,
                sourceSeat: controller,
              ),
            ],
          );
        case SetBasePowerEffect(:final power, :final duration):
          next = next.copyWith(
            powerModifiers: [
              ...next.powerModifiers,
              StatModifier(
                targetInstanceId: targetId,
                delta: power,
                duration: duration,
                sourceSeat: controller,
                isBase: true,
              ),
            ],
          );
        case ModifyCostEffect(:final delta, :final value, :final duration):
          final cost = next.unlimitedCost(found.$2, catalog);
          next = next.copyWith(
            costModifiers: [
              ...next.costModifiers,
              StatModifier(
                targetInstanceId: targetId,
                delta: value == null ? delta : value - cost,
                duration: duration,
                sourceSeat: controller,
              ),
            ],
          );
        case GrantKeywordEffect(
          :final keyword,
          :final duration,
          :final against,
          :final attribute,
          :final ability,
        ):
          // Only what is rested now can stay so.
          final count = keyword == .energyStaysRested
              ? min(effect.count ?? 0, next.energyToKeep(owner))
              : effect.count;
          if (count == 0) {
            continue;
          }
          final from = ability == null
              ? null
              : _findCard(next, sourceInstanceId)?.$2.cardId;
          next = next.copyWith(
            keywordModifiers: [
              ...next.keywordModifiers,
              KeywordModifier(
                targetInstanceId: targetId,
                keyword: keyword,
                duration: duration,
                sourceSeat: controller,
                against: against,
                attribute: attribute,
                count: count,
                ability: from == null ? ability : ability?.givenBy(from),
                abilityCardId: from,
              ),
            ],
          );
        case KoTargetEffect():
        case KoAllEffect():
        case ReturnFromTrashEffect():
        case PlayFromTrashEffect():
        case DrawThenTrashEffect():
        case MoveCardsEffect():
        case PlayCardEffect():
        case ActivateEventEffect():
        case WithTargetEffect():
        case PayOrMoreEffect():
        case RedirectAttackEffect():
        case AttachEnergyEffect():
        case RevealFromHandEffect():
          break;
        case BounceToHandEffect():
          next = _moveCharacterToZone(
            next,
            owner,
            targetId,
            toBottomDeck: false,
          );
        case BottomDeckEffect():
          next = _moveCharacterToZone(
            next,
            owner,
            targetId,
            toBottomDeck: true,
          );
        case RestTargetEffect():
          next = _rest(
            next,
            owner,
            targetId,
            effectOf: controller,
            characterOf: _characterBehind(next, sourceInstanceId, abilityId),
          );
        case SetActiveEffect():
          next = _updateInPlayCard(
            next,
            owner,
            targetId,
            (c) => c.copyWith(rested: false),
          );
        case AttachRestedEnergyEffect(:final count):
          final b = next.boardOf(controller);
          final actual = count > b.restedEnergy ? b.restedEnergy : count;
          if (actual > 0 && owner == controller) {
            next = next.withBoard(
              controller,
              b.copyWith(restedEnergy: b.restedEnergy - actual),
            );
            next = _updateInPlayCard(
              next,
              controller,
              targetId,
              (c) => c.copyWith(attachedEnergy: c.attachedEnergy + actual),
            );
            next = _reactToAttached(next, targetId, effectOf: controller);
          }
        case DrawCardsEffect():
        case AddEnergyEffect():
        case SearchTopDeckEffect():
        case TrashTopLifeEffect():
        case TrashDownToEffect():
        case TrashFaceUpLifeEffect():
        case RecoverLifeFromDeckEffect():
        case SetEnergyActiveEffect():
        case ReturnEnergyEffect():
        case RestEnergyCardsEffect():
        case ConditionalEffect():
        case UseAbilityEffect():
        case TurnLifeEffect():
        case ChooseOneEffect():
        case MayDoEffect():
        case RevealTopDeckEffect():
        case ArrangeCardsEffect():
        case PutOffEffect():
        case OpponentDoesEffect():
        case UseLifeTriggerEffect():
        case ExtraTurnEffect():
        case WinMatchEffect():
        case DealDamageEffect():
        case RevealHandEffect():
        case ForbidEffect():
        case GuessTopDeckEffect():
        case ModifyCounterEffect():
        case CardRuleEffect():
          break;
      }
    }
    return next;
  }

  /// [effects] of an ability that has started, for when it goes on.
  PendingTrigger _later(
    GameState state,
    PlayerSeat controller,
    String sourceInstanceId,
    String abilityId,
    List<EffectStep> effects, {
    AbilityTrigger trigger = .endOfTurn,
  }) => PendingTrigger(
    controller: controller,
    sourceInstanceId: sourceInstanceId,
    sourceCardId: _cardIdOf(state, sourceInstanceId),
    abilityId: abilityId,
    trigger: trigger,
    effects: effects,
    delayed: true,
  );

  /// What has started the ability [abilityId], for the log.
  AbilityTrigger _triggerOf(
    GameState state,
    String sourceInstanceId,
    String abilityId,
  ) =>
      catalog
          .require(_cardIdOf(state, sourceInstanceId))
          .abilities
          .where((ability) => ability.id == abilityId)
          .firstOrNull
          ?.trigger ??
      .endOfTurn;

  /// Tells both players which cards [seat] shows them.
  GameState _logRevealed(
    GameState state,
    PlayerSeat seat,
    String sourceInstanceId,
    List<CardInstance> cards,
  ) => _appendLog(
    state,
    actor: seat,
    type: 'cardsRevealed',
    kind: 'ability',
    sourceInstanceId: sourceInstanceId,
    message:
        '${seat.name.toUpperCase()} revealed '
        '${[for (final c in cards) catalog.of(c).nameWithId].join(', ')}.',
    revealed: cards,
  );

  /// Whether an earlier effect keeps [controller] from doing [step].
  bool _isForbidden(
    MatchView state,
    PlayerSeat controller,
    String sourceInstanceId,
    EffectStep step,
  ) {
    if (state.restrictions.isEmpty) {
      return false;
    }
    final what = switch (step) {
      DrawCardsEffect(owner: .self) => Forbidden.draw,
      SetEnergyActiveEffect() => Forbidden.setEnergyActive,
      MoveCardsEffect(
        target: TargetFilter(zone: .life, owner: .self),
        to: .hand,
      ) =>
        Forbidden.lifeToHand,
      _ => null,
    };
    return what != null &&
        state.forbidsEffect(
          controller,
          what,
          sourceType: _typeOf(state, sourceInstanceId),
        );
  }

  /// The type of the card [instanceId], wherever it is, or `null` if [state]
  /// does not show it.
  CardType? _typeOf(MatchView state, String instanceId) {
    for (final seat in PlayerSeat.values) {
      final board = state.boardOf(seat);
      for (final card in [
        ...state.cardsInPlay(seat),
        ...board.trash,
        ...board.knownHand,
        if (board is PlayerBoardState) ...[...board.life, ...board.deck],
      ]) {
        if (card.instanceId == instanceId) {
          return catalog.of(card).type;
        }
      }
    }
    return null;
  }

  /// What a player reads who can do [step] with [n].
  String _amountOf(CountedEffect step, int n) {
    final count = n == 0 ? 'no' : '$n';
    final energy = catalog.words.energy;
    final life = catalog.words.life;
    final cards = '$count card${n == 1 ? '' : 's'}';
    return switch (step) {
      AddEnergyEffect() => 'Add $count $energy',
      SetEnergyActiveEffect() => 'Set $count $energy active',
      RestEnergyCardsEffect() => 'Rest $count $energy',
      AttachEnergyEffect() ||
      AttachRestedEnergyEffect() => 'Attach $count $energy',
      TrashTopLifeEffect() => 'Trash $count $life',
      RecoverLifeFromDeckEffect() => 'Add $cards to $life',
      DrawCardsEffect() => 'Draw $cards',
    };
  }

  int _timesOf(
    GameState state,
    PlayerSeat controller,
    Per per,
    String sourceInstanceId,
  ) => per.known == .moved
      ? state.moved ~/ per.every
      : state.timesOf(
          controller,
          per,
          catalog,
          sourceInstanceId: sourceInstanceId,
        );

  /// Whether [controller] could do [step] now: all of it if [fully], or else
  /// some of it. A card pack can only ask for [fully] with the effects that
  /// are counted here.
  bool _canDo(
    GameState state,
    PlayerSeat controller,
    String sourceInstanceId,
    EffectStep step, {
    required bool fully,
  }) {
    final own = state.boardOf(controller);
    bool enough(int there, int wanted) => there >= (fully ? max(1, wanted) : 1);
    if (_isForbidden(state, controller, sourceInstanceId, step)) {
      return false;
    }
    return switch (step) {
      ModifyPowerEffect(:final per?) ||
      ModifyCostEffect(:final per?) ||
      DrawCardsEffect(:final per?) ||
      DrawThenTrashEffect(:final per?)
          when state.timesOf(
                controller,
                per,
                catalog,
                sourceInstanceId: sourceInstanceId,
              ) ==
              0 =>
        false,
      SetBasePowerEffect(sameAs: _?)
          when state.basePowerOf(
                controller,
                step,
                catalog,
                sourceInstanceId: sourceInstanceId,
              ) ==
              null =>
        false,
      MoveCardsEffect(:final target, :final maxTargets) when step.fromPile =>
        enough(switch (state.boardOf(
          target.owner == .self ? controller : controller.opponent,
        )) {
          final board when target.zone == .life => board.life.length,
          final board => board.deck.length,
        }, maxTargets),
      TargetedEffect(:final minTargets) => enough(switch (_candidates(
        state,
        controller,
        step,
        sourceInstanceId,
      )) {
        final ids when step is PlayCardEffect => _playable(
          state,
          controller,
          ids,
          step,
          sourceInstanceId,
          null,
        ).length,
        final ids when step is GrantKeywordEffect && step.orEnergy =>
          ids.length +
              state.energyToKeep(
                step.target.owner == .self ? controller : controller.opponent,
              ),
        final ids when step is RestTargetEffect && step.orEnergy =>
          ids.length +
              state
                  .boardOf(
                    step.target.owner == .self
                        ? controller
                        : controller.opponent,
                  )
                  .activeEnergy,
        final ids => ids.length,
      }, minTargets),
      RestEnergyCardsEffect(:final count, :final owner) => enough(
        state
            .boardOf(owner == .self ? controller : controller.opponent)
            .activeEnergy,
        count,
      ),
      DrawThenTrashEffect(:final drawCount, :final trashCount) => enough(
        own.hand.length +
            (_isForbidden(
                  state,
                  controller,
                  sourceInstanceId,
                  DrawCardsEffect(drawCount),
                )
                ? 0
                : drawCount),
        trashCount,
      ),
      TrashFaceUpLifeEffect() => own.lifeFaceUp.contains(true),
      ReturnEnergyEffect(downToOpponent: true, :final owner) => switch ((
        own.totalEnergy - own.energyDeck,
        state.boardOf(controller.opponent),
      )) {
        (final mine, final other) =>
          (mine - (other.totalEnergy - other.energyDeck)) *
                  (owner == .self ? 1 : -1) >
              0,
      },
      ReturnEnergyEffect(:final amount, :final owner, :final activeOnly) =>
        enough(switch (state.boardOf(
          owner == .self ? controller : controller.opponent,
        )) {
          final board when activeOnly => board.activeEnergy,
          final board => board.totalEnergy - board.energyDeck,
        }, amount),
      DrawCardsEffect(owner: .opponent, :final count) => enough(
        state.boardOf(controller.opponent).deck.length,
        count,
      ),
      DrawCardsEffect() => switch (step.countWith(own.hand.length)) {
        0 => false,
        final count => enough(own.deck.length, count),
      },
      TrashDownToEffect(:final count, :final life, :final owner) =>
        switch (state.boardOf(
          owner == .self ? controller : controller.opponent,
        )) {
          final board => (life ? board.life : board.hand).length > count,
        },
      RecoverLifeFromDeckEffect(:final count) => enough(own.deck.length, count),
      AttachEnergyEffect(:final count) => _attachTargets(
        state,
        controller,
        step,
        sourceInstanceId,
        fully ? count : 1,
      ).isNotEmpty,
      TurnLifeEffect(:final count, :final faceUp, orBottom: true) => _turnable(
        own,
        count,
        faceUp: faceUp,
        orBottom: true,
      ).isNotEmpty,
      TurnLifeEffect(:final count, :final all, :final faceUp) => enough(
        own.lifeFaceUp
            .take(all ? own.life.length : count)
            .where((up) => up != faceUp)
            .length,
        all ? own.life.length : count,
      ),
      RevealTopDeckEffect(life: true) => own.life.isNotEmpty,
      SearchTopDeckEffect(orTrash: true) =>
        own.deck.isNotEmpty || own.trash.isNotEmpty,
      RevealTopDeckEffect() ||
      SearchTopDeckEffect() ||
      ArrangeCardsEffect(life: false, owner: .self) => own.deck.isNotEmpty,
      ArrangeCardsEffect(life: false) =>
        state.boardOf(controller.opponent).deck.isNotEmpty,
      RevealHandEffect(:final owner) =>
        state
            .boardOf(owner == .self ? controller : controller.opponent)
            .hand
            .isNotEmpty,
      ArrangeCardsEffect(:final owner) =>
        owner != .opponent && own.life.isNotEmpty ||
            owner != .self &&
                state.boardOf(controller.opponent).life.isNotEmpty,
      _ => true,
    };
  }

  /// Shows the card [id] in a hand and uses its life trigger from there.
  GameState _useLifeTrigger(GameState state, String id) {
    final found = _findCard(state, id);
    if (found == null) {
      return state;
    }
    final (seat, card) = found;
    final board = state.boardOf(seat);
    final next = _appendLog(
      state.withBoard(seat, board.withShown([card].where(board.hand.contains))),
      actor: seat,
      type: 'lifeTriggerActivated',
      kind: 'ability',
      message:
          '${seat.name.toUpperCase()} showed '
          '${catalog.of(card).nameWithId} and used its '
          '[${catalog.words.trigger}].',
      revealed: [card],
    );
    return _react(
      next.copyWith(
        pendingTriggers: [
          for (final trigger in _collectCardTriggers(
            next,
            seat,
            card,
            .lifeTrigger,
          ))
            trigger.fromHand.asNext,
          ...next.pendingTriggers,
        ],
      ),
      .onLifeTriggerUsed,
      _Happening(
        // As if it lay where such a card is otherwise.
        seen: _moveCards(next, [id], .trash),
        cards: {id},
      ),
    );
  }

  /// Uses the Event [id] in the hand of [controller] without its cost.
  GameState _useEvent(GameState state, PlayerSeat controller, String id) {
    final board = state.boardOf(controller);
    final card = [
      ...board.hand,
      ...board.trash,
    ].where((card) => card.instanceId == id).firstOrNull;
    if (card == null) {
      return state;
    }
    final from = board.hand.contains(card) ? TargetZone.hand : TargetZone.trash;
    var next = _take(state, controller, card);
    next = next.withBoard(
      controller,
      _put(next.boardOf(controller), card, .trash),
    );
    next = _appendLog(
      next,
      actor: controller,
      type: 'cardPlayed',
      kind: 'play',
      sourceInstanceId: id,
      message:
          '${controller.name.toUpperCase()} used '
          '${catalog.of(card).nameWithId}.',
      explained: {card.instanceId},
    );
    next = _asNewCard(next, card);
    return _reactToPlay(next, controller, card, from: from);
  }
}
