//! `engine/battle.dart`: an attack, from its start to the damage.

use super::*;

impl Engine<'_> {
    pub(super) fn apply_declare_attack(&self, state: &GameState, actor: Seat, attacker_id: Iid, target_id: Iid) -> EngineResult {
        use RuleErrorCode::*;
        let rules = self.rules();
        if state.turn_number < rules.first_attack_turn {
            return refuse(CannotAttackNow, format!("No attacks before turn {}.", rules.first_attack_turn));
        }
        let board = state.board(actor);
        let opponent = state.board(actor.opponent());
        let Some(attacker) = std::iter::once(&board.leader).chain(&board.characters).find(|card| card.id == attacker_id) else {
            return refuse(CardNotFound, "Attacker not found on board.");
        };
        if attacker.rested {
            return refuse(CannotAttackNow, "Rested cards cannot attack.");
        }
        let def = self.catalog.card(attacker.card);
        if def.ctype == CardType::Character && state.waits_to_attack(attacker, self.catalog) {
            return refuse(CannotAttackNow, "Characters cannot attack on the turn played without [Rush].");
        }
        if !state.can_attack(attacker, self.catalog) {
            return refuse(CannotAttackNow, format!("An effect keeps {} from attacking.", def.name_with_id));
        }
        let Some(target) = std::iter::once(&opponent.leader).chain(&opponent.characters).filter(|card| card.id == target_id).last() else {
            return refuse(InvalidAttackTarget, "Attack target not found on opponent board.");
        };
        if !state.can_be_attacked(target, self.catalog, attacker) {
            let what = if target.id == opponent.leader.id {
                "the Leader"
            } else if target.rested {
                "a rested Character"
            } else {
                "an active Character"
            };
            return refuse(InvalidAttackTarget, format!("Cannot attack {what}."));
        }
        let price = state.attack_price(attacker);
        let mut next = state.clone();
        next.unseen().sequence += 1;
        next = self.rest(next, actor, attacker_id, None, None);
        next.battle = Some(ActiveBattle {
            attacker_seat: actor,
            attacker: attacker_id,
            defender_seat: actor.opponent(),
            target: target_id,
            step: BattleStep::Attack,
            counter_power_bonus: 0,
            blocker_used: false,
            remaining_leader_damage: 0,
            point: None,
            met_targets: Vec::new(),
            before_damage: None,
            is_over: false,
            at_end: Vec::new(),
        });
        next = self.log(next, |next| Entry {
            source: Some(attacker_id),
            targets: vec![target_id],
            explained: vec![attacker_id],
            ..Entry::new(
                actor,
                "attackDeclared",
                "attack",
                format!("{} attacked {}'s {} with {}.", up(actor), up(actor.opponent()), self.with_power(next, target_id), self.with_power(next, attacker_id)),
            )
        });
        next = self.enter_phase(next, &rules.attack.start);
        if price == 0 {
            return Ok(next);
        }
        // Before anything reacts to the attack.
        let pay = MoveCards {
            aim: Aim::new(TargetFilter::new(TargetOwner::Me, TargetZone::Hand), price, price),
            to: CardDestination::Trash,
            face_up: false,
            or_bottom: false,
            by_opponent: false,
            by_chance: false,
            chosen_id: None,
            from_bottom: false,
        };
        Ok(self.execute_effect_queue(next, actor, attacker_id, &ID_OF_RULES.into(), vec![Step::MoveCards(pay)]))
    }

    /// The Characters of the defender that can block this attack.
    pub(super) fn eligible_blockers(&self, state: &GameState, battle: &ActiveBattle) -> Vec<Iid> {
        if state.find_in_play(battle.attacker).is_some_and(|(_, attacker)| state.has_keyword(attacker, CardKeyword::Evasive, self.catalog)) {
            return Vec::new();
        }
        state.board(battle.defender_seat).characters.iter().filter(|card| card.id != battle.target && state.can_block(card, self.catalog)).map(|card| card.id).collect()
    }

    pub(super) fn apply_battle_action(&self, state: &GameState, actor: Seat, action: &Action) -> EngineResult {
        use RuleErrorCode::*;
        let battle = state.battle.as_ref().expect("a battle");
        if actor != battle.defender_seat {
            return refuse(NotYourTurn, "Only the defending player may act during this battle step.");
        }
        if battle.step == BattleStep::Block {
            let Action::DeclareBlocker { blocker } = action else {
                return refuse(WrongPhase, "Declare a Blocker or pass during Block Step.");
            };
            let mut next = state.clone();
            next.unseen().sequence += 1;
            let Some(blocker_id) = *blocker else { return Ok(self.leave_phase(next)) };
            if !self.eligible_blockers(&next, battle).contains(&blocker_id) {
                return refuse(InvalidBlocker, "Chosen card is not an active eligible [Blocker].");
            }
            // As it was before it rested.
            let blocker = next.find_in_play(blocker_id).unwrap().1.clone();
            next = self.rest(next, actor, blocker_id, None, None);
            let now = next.battle.as_mut().unwrap();
            *now = ActiveBattle { target: blocker_id, blocker_used: true, ..battle.clone() };
            next = self.log(next, |next| Entry {
                source: Some(blocker_id),
                targets: vec![battle.attacker],
                explained: vec![blocker_id],
                ..Entry::new(actor, "blockerDeclared", "block", format!("{} blocked with {}.", up(actor), self.with_power(next, blocker_id)))
            });
            let triggers = self.collect_card_triggers(&next, actor, &blocker, AbilityTrigger::OnBlock, None);
            let mut reacted = if self.catalog.uses_trigger(AbilityTrigger::OnBlockerUsed) {
                let seen = next.clone();
                self.react(enqueue(next, triggers), AbilityTrigger::OnBlockerUsed, &Happening::new(&seen, vec![blocker_id]))
            } else {
                enqueue(next, triggers)
            };
            // What wins the match does not wait for what else the Blocker does.
            let wins = |t: &PendingTrigger| t.effects.iter().any(|e| matches!(e, Step::WinMatch));
            if reacted.pending_triggers.iter().any(wins) {
                let (first, rest): (Vec<_>, Vec<_>) = std::mem::take(&mut reacted.unseen().pending_triggers).into_iter().partition(wins);
                reacted.unseen().pending_triggers = first.into();
                reacted.unseen().pending_triggers.extend(rest);
            }
            return Ok(reacted);
        }
        if battle.step != BattleStep::Counter {
            return refuse(WrongPhase, "Unexpected battle step.");
        }
        let hand_id = match action {
            Action::PassCounter => {
                let mut next = state.clone();
                next.unseen().sequence += 1;
                return Ok(self.leave_phase(next));
            }
            Action::PlayCounter { hand } => *hand,
            _ => return refuse(WrongPhase, "Play a Counter card or pass Counter Step."),
        };
        let board = state.board(actor);
        let Some(index) = board.hand.iter().position(|card| card.id == hand_id) else {
            return refuse(CardNotFound, "Counter card not in hand.");
        };
        let card = board.hand[index].clone();
        let def = self.catalog.card(card.card);
        // A card with a Counter value.
        let counter = state.counter_of(&card, self.catalog);
        if def.ctype == CardType::Character || counter > 0 {
            if counter <= 0 {
                return refuse(InvalidCounter, format!("{} has no Counter value.", def.name_with_id));
            }
            let mut next = state.clone();
            next.unseen().sequence += 1;
            let board = next.board_mut(actor);
            let card = board.hand.remove(index);
            board.seen_leaving(card.card);
            let card_id = card.id;
            board.trash.push(card);
            next.battle.as_mut().unwrap().counter_power_bonus += counter;
            let target = battle.target;
            next = self.log(next, |next| Entry {
                source: Some(card_id),
                targets: vec![target],
                explained: vec![card_id],
                ..Entry::new(
                    actor,
                    "counterPlayed",
                    "counter",
                    format!("{} countered with {} (+{counter}){}.", up(actor), def.name_with_id, self.power_now(next, target)),
                )
            });
            return Ok(next);
        }
        // An Event with a Counter ability, which is paid for.
        if def.ctype == CardType::Event && def.has_ability_for(AbilityTrigger::Counter) {
            let cost = state.effective_cost(&card, self.catalog);
            if board.active_energy < cost {
                return refuse(InsufficientEnergy, format!("Need {cost} active Energy to play Counter Event {}.", def.name_with_id));
            }
            let ability = &def.abilities_for(AbilityTrigger::Counter)[0];
            let mut next = state.clone();
            next.unseen().sequence += 1;
            let board = next.board_mut(actor);
            board.active_energy -= cost;
            board.rested_energy += cost;
            board.hand.remove(index);
            board.seen_leaving(card.card);
            board.trash.push(card.clone());
            let target = battle.target;
            next = self.log(next, |_| Entry {
                source: Some(card.id),
                targets: vec![target],
                explained: vec![card.id],
                explains_energy: true,
                ..Entry::new(
                    actor,
                    "counterEventPlayed",
                    "counter",
                    format!("{} played the [{}] {} for {cost} {}.", up(actor), self.rules().counter_word, def.name_with_id, self.rules().energy_word),
                )
            });
            // Its own effects come before the reactions to it, and can ask.
            next = self.remember(next, TurnEvent::EventPlayed, actor, &card);
            let seen = self.catalog.uses_trigger(AbilityTrigger::OnEventPlayed).then(|| next.clone());
            if next.conditions_met(actor, &ability.conditions, self.catalog, card.id) && self.can_pay_costs(&next, actor, &card, &ability.costs).is_none() {
                crate::seen_ability!(def.id, ability.id);
                let mut effects = self.chosen_costs(&next, actor, &card, &ability.costs, &ability.effects);
                next = self.pay_costs(next, actor, &card, &ability.costs);
                effects.extend(ability.effects.iter().cloned());
                next = self.execute_effect_queue(next, actor, card.id, &ability.id, effects);
            }
            // Dart's `_reactToEvent`, without remembering it again.
            return Ok(match seen {
                Some(_) => self.react_here(next, AbilityTrigger::OnEventPlayed, vec![card.id], |_| {}),
                None => next,
            });
        }
        refuse(InvalidCounter, format!("{} cannot be played during Counter Step.", def.name_with_id))
    }

    pub(super) fn deal_damage(&self, before: GameState) -> GameState {
        let mut state = before;
        if self.catalog.uses_trigger(AbilityTrigger::OnBattleEnd) {
            let seen = Rc::new(state.clone());
            state.battle.as_mut().expect("a battle").before_damage = Some(seen);
        }
        let battle = state.battle.as_ref().expect("a battle");
        let (attacker_seat, defender_seat) = (battle.attacker_seat, battle.defender_seat);
        let (Some((_, attacker)), Some((_, target))) = (state.find_in_play(battle.attacker), state.find_in_play(battle.target)) else {
            return state;
        };
        let (attacker, target) = (attacker.clone(), target.clone());
        let attacker_power = state.effective_power(attacker_seat, &attacker, self.catalog);
        let defender_power = state.effective_power(defender_seat, &target, self.catalog);
        let target_is_character = self.catalog.card(target.card).ctype == CardType::Character;
        let rules = self.rules();
        let hits = attacker_power > defender_power || attacker_power == defender_power && rules.tie_hits;
        let attacker_falls = rules.weaker_attacker_falls && attacker_power <= defender_power && target_is_character;
        let (attacker_id, target_id) = (attacker.id, target.id);
        let mut next = self.log(state, |_| Entry {
            source: Some(attacker_id),
            targets: vec![target_id],
            ..if hits {
                Entry::new(attacker_seat, "attackHit", "battle", format!("The attack hit ({attacker_power} against {defender_power})."))
            } else {
                Entry::new(defender_seat, "attackBlockedOrDefended", "battle", format!("The attack failed ({attacker_power} against {defender_power})."))
            }
        });
        if target_is_character {
            next = self.remember(next, TurnEvent::BattledCharacter, attacker_seat, &attacker);
        }
        if self.catalog.card(attacker.card).ctype == CardType::Character {
            next = self.remember(next, TurnEvent::BattledCharacter, defender_seat, &target);
        }
        if !hits || target_is_character {
            let mut fallen = Vec::new();
            if hits {
                fallen.push(target.id);
            }
            if attacker_falls {
                fallen.push(attacker.id);
            }
            let removal = PendingRemoval {
                controller: attacker_seat,
                source: attacker.id,
                ability_id: ID_OF_RULES.into(),
                effect: None,
                target_ids: fallen.clone(),
                leaving: unique(fallen.iter().copied()),
                offered: Vec::new(),
                remaining_effects: Vec::new(),
                moved: 0,
                is_damage: false,
            };
            return match self.offer_instead(&next, removal) {
                Some(waiting) => waiting,
                None => self.ko_in_battle(next, &fallen),
            };
        }
        let damage = self.damage(&next, defender_seat, attacker_seat, attacker.id, &ID_OF_RULES.into(), None, Vec::new());
        match self.offer_instead(&next, damage) {
            Some(waiting) => waiting,
            None => self.hit_leader(next),
        }
    }

    pub(super) fn hit_leader(&self, mut state: GameState) -> GameState {
        let battle = state.battle.as_ref().expect("a battle");
        let attacker = state.find_in_play(battle.attacker).expect("the attacker").1;
        let life = state.board(battle.defender_seat).life.len() as i64;
        if life == 0 {
            let winner = battle.attacker_seat;
            let message = format!("{} dealt the last damage at 0 {}!", up(winner), self.rules().life_word);
            return self.finish_match(state, winner, EndReason::ZeroLifeDamage, winner, message);
        }
        let hits = if state.has_keyword(attacker, CardKeyword::DoubleAttack, self.catalog) { 2 } else { 1 };
        let battle = state.battle.as_mut().unwrap();
        battle.step = BattleStep::Damage;
        battle.remaining_leader_damage = hits.min(life);
        state
    }

    pub(super) fn ko_in_battle(&self, state: GameState, fallen: &[Iid]) -> GameState {
        let battle = state.battle.as_ref().expect("a battle");
        let (attacker, target) = (battle.attacker, battle.target);
        let mut next = self.ko_characters_batch(state, fallen, Some(CardKeyword::BattleProof), None, true);
        for (winner, loser) in [(attacker, target), (target, attacker)] {
            if fallen.contains(&loser) && next.find_in_play(loser).is_none() {
                next = self.react_here(next, AbilityTrigger::OnBattleKo, vec![winner], |event| event.in_battle = true);
            }
        }
        // What the fallen do comes after the attack, if nothing else does.
        let (phase, done) = self.phase_of(&next);
        if done == phase.auto.len() && self.exit_of(&next) == FINISH_PHASE {
            self.end_battle(next)
        } else {
            next
        }
    }

    pub(super) fn end_battle(&self, mut state: GameState) -> GameState {
        let battle = state.battle.as_ref().expect("a battle");
        let mut triggers = match &battle.before_damage {
            Some(seen) => self.collect_battle_triggers(&state, AbilityTrigger::OnBattleEnd, seen),
            None => Vec::new(),
        };
        triggers.extend(battle.at_end.iter().cloned());
        if triggers.is_empty() {
            return self.cleanup_battle(state);
        }
        state.battle.as_mut().unwrap().is_over = true;
        enqueue(state, triggers)
    }

    pub(super) fn cleanup_battle(&self, mut state: GameState) -> GameState {
        state.battle = None;
        without_modifiers(state, |duration, _| (duration != ModifierDuration::ThisBattle).then_some(duration))
    }
}
