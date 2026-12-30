//! `engine/turn.dart`: the turn and the attack as walks through the phases
//! of the rules file.

use super::*;

const MAX_STEPS: i64 = 1000;

impl Engine<'_> {
    pub(super) fn start_turn(&self, state: GameState, active: Seat, turn_number: i64) -> GameState {
        let mut next = without_modifiers(state, |duration, source| match duration {
            ModifierDuration::UntilStartOfNextTurn if source == active => None,
            // This is that turn.
            ModifierDuration::UntilEndOfNextTurn if source == active => Some(ModifierDuration::ThisTurn),
            _ => Some(duration),
        });
        // Once per turn means in each turn, also in that of the opponent.
        for board in &mut next.boards {
            board.leader.used.clear();
            board.characters.iter_mut().for_each(|card| card.used.clear());
            if let Some(stage) = &mut board.stage {
                stage.used.clear();
            }
        }
        next.turn_number = turn_number;
        next.active_player = active;
        next.hands_trashed.clear();
        next.remembered.clear();
        next = self.enter_phase(next, &self.rules().turn.start);
        self.log(next, |_| Entry::new(active, "turnStarted", "turn", format!("Turn {turn_number} started. It is {}'s turn.", up(active))))
    }

    fn finish_turn(&self, state: GameState) -> GameState {
        let active = state.active_player;
        for seat in [active, active.opponent()] {
            if state.board(seat).deck.is_empty() && self.empty_deck_of(&state, seat) == EmptyDeck::LosesAtEndOfTurn {
                return self.deck_out(state, seat);
            }
        }
        let mut next = without_modifiers(state, |duration, source| match duration {
            ModifierDuration::ThisTurn | ModifierDuration::ThisBattle => None,
            ModifierDuration::UntilEndOfOpponentTurn => (source == active).then_some(duration),
            ModifierDuration::UntilStartOfNextTurn | ModifierDuration::UntilEndOfNextTurn | ModifierDuration::Continuous => Some(duration),
        });
        let to = next.unseen().next_turn_of.take().unwrap_or(active.opponent());
        let turn = next.turn_number + 1;
        self.start_turn(next, to, turn)
    }

    /// Lets the match go on until a player has to act or it is over.
    pub(super) fn advance(&self, state: GameState) -> GameState {
        let mut next = state;
        let mut steps = next.ability_steps;
        while !next.is_game_over() {
            if let Some(loser) = self.without_life(&next) {
                let message = format!("{} ran out of {}!", up(loser), self.rules().life_word);
                return self.finish_match(next, loser.opponent(), EndReason::ZeroLifeDamage, loser.opponent(), message);
            }
            if let Some(prompt) = &next.prompt {
                let is_only_order = matches!(prompt, Prompt::ConfirmAbility { others, .. } if !others.is_empty());
                next.unseen().ability_steps = if is_only_order { steps } else { 0 };
                return next;
            }
            next = self.catch_up(next, None, None, None, &[], false);
            if !next.pending_removals.is_empty() {
                next = self.resolve_removal(next);
            } else if !next.pending_triggers.is_empty() {
                steps += 1;
                if steps < MAX_STEPS {
                    next = self.resolve_next_trigger(next);
                } else {
                    // Such as a card that comes back from the trash whenever
                    // it is K.O.'d.
                    next.unseen().pending_triggers.clear();
                    next = self.log(next, |_| {
                        Entry::new(None, "abilitiesStopped", "", "These abilities would start each other forever, so they stop here.".to_string())
                    });
                }
            } else if next.phase == TurnPhase::Mulligan {
                // What happens at the start of the match is done.
                next = self.deal_hands(next);
            } else if next.battle.as_ref().is_some_and(|battle| battle.is_over) {
                next = self.cleanup_battle(next);
            } else if next.battle.as_ref().is_some_and(|battle| battle.remaining_leader_damage > 0) {
                next = self.take_next_life(next);
            } else {
                let (phase, done) = self.phase_of(&next);
                if let Some(met) = self.meet(&next, phase, done) {
                    next = met;
                } else if done < phase.auto.len() {
                    let point = PhasePoint { id: phase.id.as_str().into(), steps_done: done as i64 + 1 };
                    match &mut next.battle {
                        Some(battle) => battle.point = Some(point),
                        None => next.unseen().turn_point = Some(point),
                    }
                    next = self.run_step(next, &phase.auto[done]);
                } else if self.waits_for_player(&next, phase) {
                    next.unseen().ability_steps = 0;
                    return next;
                } else {
                    next = self.leave_phase(next);
                }
            }
        }
        next
    }

    fn without_life(&self, state: &GameState) -> Option<Seat> {
        if self.rules().life_loss != LifeLoss::AtZero || state.turn_number <= 0 {
            return None;
        }
        [state.active_player.opponent(), state.active_player].into_iter().find(|seat| state.board(*seat).life.is_empty())
    }

    /// The phase that the turn or the attack is in, and how many of its steps
    /// are done.
    pub(super) fn phase_of(&self, state: &GameState) -> (&RulesPhase, usize) {
        let battle = state.battle.as_ref();
        let graph = if battle.is_none() { &self.rules().turn } else { &self.rules().attack };
        let point = match battle {
            None => state.turn_point.as_ref(),
            Some(battle) => battle.point.as_ref(),
        };
        if let Some(point) = point {
            if let Some(phase) = graph.phase(&point.id) {
                return (phase, point.steps_done as usize);
            }
        }
        let has = |phase: &RulesPhase, action| phase.actions.contains(&action);
        let phase = graph
            .phases
            .iter()
            .find(|phase| match battle.map(|battle| battle.step) {
                None => !phase.actions.is_empty(),
                Some(BattleStep::Block) => has(phase, RulesAction::Block),
                Some(BattleStep::Counter) => has(phase, RulesAction::Counter),
                Some(BattleStep::Attack | BattleStep::Damage) => phase.auto.iter().any(|step| step.kind == RulesStepKind::DealDamage),
            })
            .expect("a phase for this point of the match");
        (phase, if phase.actions.is_empty() { 0 } else { phase.auto.len() })
    }

    fn meet(&self, state: &GameState, phase: &RulesPhase, done: usize) -> Option<GameState> {
        let battle = state.battle.as_ref()?;
        if battle.met_targets.contains(&battle.target)
            || !self.catalog.uses_trigger(AbilityTrigger::OnBattle)
            || !(phase.actions.contains(&RulesAction::Counter) && self.rules().attack.is_last_to_act(phase))
                && (done == phase.auto.len() || phase.auto[done].kind != RulesStepKind::DealDamage)
        {
            return None;
        }
        let triggers = self.collect_battle_triggers(state, AbilityTrigger::OnBattle, state);
        let mut next = state.clone();
        let battle = next.battle.as_mut().unwrap();
        battle.met_targets.push(battle.target);
        Some(enqueue(next, triggers))
    }

    pub(super) fn collect_battle_triggers(&self, state: &GameState, timing: AbilityTrigger, seen: &GameState) -> Vec<PendingTrigger> {
        let battle = state.battle.as_ref().expect("a battle");
        let mut all = Vec::new();
        for id in [battle.attacker, battle.target] {
            if let Some((seat, card)) = state.find_in_play(id) {
                let mut event = Happening::new(seen, vec![battle.opposite(id).unwrap()]);
                event.in_battle = true;
                all.extend(self.collect_card_triggers(state, seat, card, timing, Some(&event)));
            }
        }
        all
    }

    fn waits_for_player(&self, state: &GameState, phase: &RulesPhase) -> bool {
        match &state.battle {
            Some(battle) if phase.actions.contains(&RulesAction::Block) => {
                !battle.blocker_used && !self.eligible_blockers(state, battle).is_empty()
            }
            _ => !phase.actions.is_empty() && !state.turn_ending,
        }
    }

    pub(super) fn enter_phase(&self, mut state: GameState, id: &str) -> GameState {
        let point = PhasePoint { id: id.into(), steps_done: 0 };
        if let Some(battle) = &mut state.battle {
            let actions = &self.rules().attack.phase(id).expect("a phase of the attack").actions;
            battle.point = Some(point);
            battle.step = if actions.contains(&RulesAction::Block) {
                BattleStep::Block
            } else if actions.contains(&RulesAction::Counter) {
                BattleStep::Counter
            } else {
                BattleStep::Attack
            };
            return state;
        }
        let phase = self.rules().turn.phase(id).expect("a phase of the turn");
        state.unseen().turn_point = Some(point);
        if !phase.actions.is_empty() {
            let opponent = state.active_player.opponent();
            let (due, later): (Vec<_>, Vec<_>) = std::mem::take(&mut state.unseen().at_opponents_main).into_iter().partition(|t| t.controller == opponent);
            state.unseen().pending_triggers.extend(due);
            state.unseen().at_opponents_main = later.into();
        }
        state.unseen().phase = if !phase.actions.is_empty() {
            TurnPhase::Main
        } else {
            match phase.auto.first() {
                Some(step) if step.kind == RulesStepKind::Draw => TurnPhase::Draw,
                Some(step) if step.kind == RulesStepKind::GainEnergy => TurnPhase::Energy,
                Some(step) if step.kind == RulesStepKind::DiscardDownTo || step.trigger == Some(AbilityTrigger::EndOfTurn) => TurnPhase::End,
                _ => TurnPhase::Refresh,
            }
        };
        state
    }

    /// The phase that comes after the one that `state` is in.
    pub(super) fn exit_of(&self, state: &GameState) -> &str {
        let exits = &self.phase_of(state).0.exits;
        &exits.iter().find(|exit| self.holds(state, &exit.when)).expect("an exit of the phase").to
    }

    fn holds(&self, state: &GameState, conditions: &[Condition]) -> bool {
        state.conditions_met(state.active_player, conditions, self.catalog, state.board(state.active_player).leader.id)
    }

    pub(super) fn leave_phase(&self, mut state: GameState) -> GameState {
        // An attack ends early if the attacker or its target has left play.
        // After a phase in which the defender acts, that waits for the next
        // one, because stored matches were played that way.
        if let Some(battle) = &state.battle {
            if self.phase_of(&state).0.actions.is_empty()
                && (state.find_in_play(battle.attacker).is_none() || state.find_in_play(battle.target).is_none())
            {
                return self.end_battle(state);
            }
        }
        let to = if state.turn_ending { FINISH_PHASE.to_string() } else { self.exit_of(&state).to_string() };
        if to != FINISH_PHASE {
            return self.enter_phase(state, &to);
        }
        if state.battle.is_some() {
            return self.end_battle(state);
        }
        if !state.at_end_of_turn.is_empty() {
            let active = state.active_player;
            let (own, other): (Vec<_>, Vec<_>) = std::mem::take(&mut state.unseen().at_end_of_turn).into_iter().partition(|t| t.controller == active);
            state.unseen().turn_ending = true;
            state.unseen().pending_triggers = own.into();
            state.unseen().pending_triggers.extend(other);
            return state;
        }
        state.unseen().turn_ending = false;
        self.finish_turn(state)
    }

    fn run_step(&self, mut state: GameState, step: &RulesStep) -> GameState {
        if !self.holds(&state, &step.when) {
            return state;
        }
        let active = state.active_player;
        match step.kind {
            RulesStepKind::ReadyCards => {
                let ids: Vec<Iid> = state.cards_in_play(active).map(|card| card.id).collect();
                let stays: Vec<Iid> = state
                    .cards_in_play(active)
                    .filter(|card| card.rested && state.has_keyword(card, CardKeyword::StaysRested, self.catalog))
                    .map(|card| card.id)
                    .collect();
                for card in state.board_mut(active).in_play_mut() {
                    if !stays.contains(&card.id) {
                        card.rested = false;
                    }
                }
                state.keyword_modifiers.retain(|m| m.keyword != CardKeyword::StaysRested || !ids.contains(&m.target));
                state
            }
            RulesStepKind::ReturnEnergy => {
                let kept = state.energy_kept_rested(active);
                let leader = state.board(active).leader.id;
                let board = state.board_mut(active);
                let mut attached = std::mem::take(&mut board.leader.attached_energy);
                for card in &mut board.characters {
                    attached += std::mem::take(&mut card.attached_energy);
                }
                board.active_energy += board.rested_energy - kept + attached;
                board.rested_energy = kept;
                state.keyword_modifiers.retain(|m| m.keyword != CardKeyword::EnergyStaysRested || m.target != leader);
                if kept == 0 {
                    return state;
                }
                self.log(state, |_| {
                    Entry::new(active, "energyKeptRested", "energy", format!("{kept} {} of {} stayed rested.", self.rules().energy_word, up(active)))
                })
            }
            RulesStepKind::Draw => self.draw_cards(state, active, step.count, true),
            RulesStepKind::GainEnergy => {
                let added = step.count.min(state.board(active).energy_deck);
                if added == 0 {
                    return state;
                }
                // Asked before there is more.
                let to_leader = i64::from(state.leader_has(active, CardKeyword::TakesNewEnergy, self.catalog));
                let board = state.board_mut(active);
                board.active_energy += added - to_leader;
                board.energy_deck -= added;
                board.leader.attached_energy += to_leader;
                let (leader, leader_card) = (board.leader.id, board.leader.card);
                state = self.log(state, |_| Entry {
                    explains_energy: true,
                    ..Entry::new(
                        active,
                        "energyGained",
                        "energy",
                        format!(
                            "{} gained {added} {}{}.",
                            up(active),
                            self.rules().energy_word,
                            if to_leader == 0 { String::new() } else { format!(", and {to_leader} of it went to {}", self.catalog.card(leader_card).name_with_id) }
                        ),
                    )
                });
                if to_leader == 0 {
                    state
                } else {
                    self.react_to_attached(state, leader)
                }
            }
            RulesStepKind::DiscardDownTo => {
                let board = state.board(active);
                let (leader, over) = (board.leader.id, (board.hand.len() as i64 - step.count).max(0));
                self.execute_effect_queue(state, active, leader, &ID_OF_RULES.into(), vec![Step::DrawThenTrash { draw_count: 0, trash_count: over, per: None }])
            }
            RulesStepKind::Trigger => {
                let trigger = step.trigger.expect("a trigger of the step");
                let Some(battle) = &state.battle else {
                    let seat = if trigger == AbilityTrigger::EndOfOpponentTurn { active.opponent() } else { active };
                    let triggers = self.collect_board_triggers(&state, seat, trigger, None);
                    return enqueue(state, triggers);
                };
                if state.find_in_play(battle.attacker).is_none() {
                    return state;
                }
                let mut triggers = Vec::new();
                if trigger == AbilityTrigger::OnOpponentAttack {
                    for (timing, card) in [(AbilityTrigger::OnOpponentAttack, battle.attacker), (AbilityTrigger::OnAttacked, battle.target)] {
                        triggers.extend(self.collect_board_triggers(&state, battle.defender_seat, timing, Some(&Happening::new(&state, vec![card]))));
                    }
                } else {
                    triggers = self.collect_board_triggers(&state, active, trigger, Some(&Happening::new(&state, vec![battle.attacker])));
                }
                enqueue(state, triggers)
            }
            RulesStepKind::DealDamage => self.deal_damage(state),
        }
    }
}

/// `state` with the modifiers that `left` keeps, for as long as it says.
pub(super) fn without_modifiers(mut state: GameState, left: impl Fn(ModifierDuration, Seat) -> Option<ModifierDuration>) -> GameState {
    let is = &mut *state;
    for modifiers in [&mut is.power_modifiers, &mut is.cost_modifiers] {
        modifiers.retain_mut(|m| left(m.duration, m.source_seat).map(|d| m.duration = d).is_some());
    }
    state.keyword_modifiers.retain_mut(|m| {
        // Those last until the refresh in which they count.
        m.keyword == CardKeyword::StaysRested
            || m.keyword == CardKeyword::EnergyStaysRested
            || left(m.duration, m.source_seat).map(|d| m.duration = d).is_some()
    });
    state.restrictions.retain_mut(|r| left(r.duration, r.source_seat).map(|d| r.duration = d).is_some());
    state
}
