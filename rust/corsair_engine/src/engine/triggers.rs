//! `engine/triggers.dart`: which abilities start when something happens, and
//! how they and what they replace are resolved.

use super::*;

impl Engine<'_> {
    /// Why `ability` of `source` cannot start now. Dart gives the reason in
    /// words, which only the log uses.
    pub(super) fn cannot_trigger(&self, state: &GameState, controller: Seat, source: &Card, ability: &CardAbility) -> bool {
        !matches!(ability.trigger, AbilityTrigger::OnKo | AbilityTrigger::LifeTrigger | AbilityTrigger::OnPlay)
            && source.attached_energy < ability.energy_required
            || ability.once_per_turn && source.used.contains(&ability.id)
            || !state.conditions_met(controller, &ability.conditions, self.catalog, source.id)
            || self.can_pay_costs(state, controller, source, &ability.costs).is_some()
    }

    /// Why [`Engine::cannot_trigger`] says so, for the log.
    fn why_not_triggered(&self, state: &GameState, controller: Seat, source: &Card, ability: &CardAbility) -> String {
        if !matches!(ability.trigger, AbilityTrigger::OnKo | AbilityTrigger::LifeTrigger | AbilityTrigger::OnPlay) && source.attached_energy < ability.energy_required {
            return format!("too little {} is attached", self.rules().energy_word);
        }
        if ability.once_per_turn && source.used.contains(&ability.id) {
            return "it was used in this turn".to_string();
        }
        if !state.conditions_met(controller, &ability.conditions, self.catalog, source.id) {
            return "its conditions do not hold".to_string();
        }
        self.can_pay_costs(state, controller, source, &ability.costs).map_or(String::new(), |error| error.message)
    }

    /// Why [`Engine::is_skipped`] says so, for the log.
    fn why_skipped(&self, state: &GameState, trigger: &PendingTrigger) -> String {
        let in_play = state.find_in_play(trigger.source).map(|(_, card)| card);
        let requires_in_play = !trigger.delayed
            && !matches!(trigger.trigger, AbilityTrigger::OnKo | AbilityTrigger::LifeTrigger | AbilityTrigger::Counter | AbilityTrigger::OnPlay);
        if requires_in_play && in_play.is_none() {
            return "it has left play".to_string();
        }
        let out_of_play = Card::new(trigger.source, trigger.source_card);
        let source = in_play.unwrap_or(&out_of_play);
        if requires_in_play && source.attached_energy < trigger.energy_required {
            return format!("too little {} is attached", self.rules().energy_word);
        }
        if in_play.is_some() && !trigger.delayed && trigger.source_card == source.card && state.has_keyword(source, CardKeyword::Silenced, self.catalog) {
            return "it is silenced".to_string();
        }
        if trigger.once_per_turn && source.used.contains(&trigger.ability_id) {
            return "it was used in this turn".to_string();
        }
        if !state.conditions_met(trigger.controller, &trigger.conditions, self.catalog, source.id) {
            return "its conditions no longer hold".to_string();
        }
        "its cost can no longer be paid".to_string()
    }

    fn is_about(&self, ability: &CardAbility, controller: Seat, source: &Card, event: &Happening) -> bool {
        if event.whose.is_some_and(|whose| whose != controller)
            || event.count < ability.min
            || (if ability.trigger == AbilityTrigger::OnCharacterLeft {
                ability.to_hand && !event.is_in_hand
            } else {
                ability.to_hand != event.to_hand_of.is_some()
            })
            || ability.from.is_some() && ability.from != event.from
        {
            return false;
        }
        if !ability.by.is_empty()
            && !ability.by.iter().any(|cause| match cause {
                AbilityCause::Effect => event.effect_of.is_some(),
                AbilityCause::OwnEffect => event.effect_of == Some(controller),
                AbilityCause::OpponentEffect => event.effect_of == Some(controller.opponent()),
                AbilityCause::OpponentCharacter => {
                    event.character_of == Some(controller.opponent()) && event.effect_of == Some(controller.opponent())
                }
                AbilityCause::Battle => event.in_battle,
                AbilityCause::Ko => event.is_ko,
            })
        {
            return false;
        }
        match (&ability.watch, event.to_hand_of) {
            (Some(watch), Some(to)) => match watch.owner {
                TargetOwner::Me => to == controller,
                TargetOwner::Opponent => to == controller.opponent(),
                TargetOwner::Any => true,
            },
            (Some(watch), None) => event.seen.find_targets(controller, watch, self.catalog, source.id).iter().any(|id| event.cards.contains(id)),
            (None, _) => event.whose.is_some() || ability.trigger == AbilityTrigger::OnOpponentAttack || event.cards.contains(&source.id),
        }
    }

    pub(super) fn collect_card_triggers(&self, state: &GameState, controller: Seat, source: &Card, timing: AbilityTrigger, event: Option<&Happening>) -> Vec<PendingTrigger> {
        let def = self.catalog.card(source.card);
        // Most cards have none, and nothing gave them one.
        if !def.has_ability_for(timing) && state.keyword_modifiers.is_empty() {
            return Vec::new();
        }
        let mut out: Vec<PendingTrigger> = Vec::new();
        let given: Vec<(&CardAbility, CardId)> = state
            .keyword_modifiers
            .iter()
            .filter(|m| m.target == source.id)
            .filter_map(|m| {
                let ability = m.ability.as_deref().filter(|ability| ability.trigger == timing)?;
                Some((ability, m.ability_card_id.as_ref().map_or(source.card, |id| self.catalog.require(id).index)))
            })
            .collect();
        // Most cards have none, and to ask who is silenced takes long.
        let has_own = def.has_ability_for(timing) && !state.has_keyword(source, CardKeyword::Silenced, self.catalog);
        if !has_own && given.is_empty() {
            return out;
        }
        if timing == AbilityTrigger::OnPlay && state.loses_on_play(controller, def.ctype, self.catalog) {
            if state.mark.is_some() {
                let own = def.abilities_for(timing).iter().filter(|_| has_own).map(|ability| (&**ability, def.index));
                for (printed, card_id) in own.chain(given.iter().copied()) {
                    self.note(state, card_id, &printed.id, "an effect keeps it from happening");
                }
            }
            return out;
        }
        let saves = if timing.replaces() { event.map(|event| event.cards[0]) } else { None };
        let own = def.abilities_for(timing).iter().filter(|_| has_own).map(|ability| (&**ability, def.index, false));
        for (printed, card_id, is_given) in own.chain(given.iter().map(|(ability, card)| (*ability, *card, true))) {
            let ability = match event {
                None => printed.clone(),
                Some(event) => printed.about(&event.cards),
            };
            let fits = match event {
                None => ability.by.is_empty(),
                Some(event) => self.is_about(&ability, controller, source, event),
            };
            if !fits || self.cannot_trigger(state, controller, source, &ability) {
                if fits && state.mark.is_some() {
                    self.note(state, card_id, &ability.id, &self.why_not_triggered(state, controller, source, &ability));
                }
                continue;
            }
            // Its other start is about the same event. A given one is another
            // ability, even with the same name.
            if !is_given && out.iter().any(|t| t.ability_id == ability.id) {
                continue;
            }
            let count = event.map_or(0, |event| event.count);
            out.push(PendingTrigger {
                controller,
                source: source.id,
                source_card: card_id,
                ability_id: ability.id.clone(),
                trigger: ability.trigger,
                effects: ability
                    .effects
                    .iter()
                    .map(|step| match step {
                        Step::Draw { count: each, per_trigger_card: true, .. } => draw(each * count),
                        step => step.clone(),
                    })
                    .collect(),
                costs: ability.costs.clone(),
                conditions: ability.conditions.clone(),
                energy_required: ability.energy_required,
                once_per_turn: ability.once_per_turn,
                // A life trigger only gets here after its player said yes.
                optional: ability.optional && timing != AbilityTrigger::LifeTrigger,
                saves,
                saves_too: Vec::new(),
                delayed: false,
                is_next: false,
            });
        }
        out
    }

    pub(super) fn collect_board_triggers(&self, state: &GameState, seat: Seat, timing: AbilityTrigger, event: Option<&Happening>) -> Vec<PendingTrigger> {
        let mut found = Vec::new();
        for source in state.cards_in_play(seat) {
            found.extend(self.collect_card_triggers(state, seat, source, timing, event));
        }
        found
    }

    fn reactions(&self, state: &GameState, timing: AbilityTrigger, event: &Happening) -> Vec<PendingTrigger> {
        let mut all = Vec::new();
        if !state.is_game_over() && self.catalog.uses_trigger(timing) {
            for seat in [state.active_player, state.active_player.opponent()] {
                all.extend(self.collect_board_triggers(state, seat, timing, Some(event)));
            }
        }
        all
    }

    /// Lets the abilities for `timing` start that are about `event`.
    pub(super) fn react(&self, state: GameState, timing: AbilityTrigger, event: &Happening) -> GameState {
        let triggers = self.reactions(&state, timing, event);
        enqueue(state, triggers)
    }

    /// `react` to what `state` itself shows.
    pub(super) fn react_here(&self, state: GameState, timing: AbilityTrigger, cards: Vec<Iid>, set: impl FnOnce(&mut Happening)) -> GameState {
        if state.is_game_over() || !self.catalog.uses_trigger(timing) {
            return state;
        }
        let mut event = Happening::new(&state, cards);
        set(&mut event);
        let triggers = self.reactions(&state, timing, &event);
        enqueue(state, triggers)
    }

    pub(super) fn react_to_play(&self, mut state: GameState, controller: Seat, card: &Card, from: TargetZone, effect_of: Option<Seat>, character_of: Option<Seat>) -> GameState {
        // What was put off before it left was about the card that it was then.
        let detach = |triggers: &mut Vec<PendingTrigger>| {
            for t in triggers.iter_mut().filter(|t| t.delayed) {
                *t = t.without_card(card.id);
            }
        };
        detach(&mut state.unseen().at_end_of_turn);
        detach(&mut state.unseen().at_opponents_main);
        if let Some(battle) = &mut state.battle {
            detach(&mut battle.at_end);
        }
        detach(&mut state.unseen().pending_triggers);
        let ctype = self.catalog.card(card.card).ctype;
        let mut triggers = self.collect_card_triggers(&state, controller, card, AbilityTrigger::OnPlay, None);
        if ctype == CardType::Event {
            // What reacts to an Event waits until the Event is done.
            triggers.iter_mut().for_each(|t| t.is_next = true);
        }
        let next = enqueue(state, triggers);
        match ctype {
            CardType::Character => self.react_here(next, AbilityTrigger::OnCharacterPlayed, vec![card.id], |event| {
                event.from = Some(from);
                event.effect_of = effect_of;
                event.character_of = character_of;
            }),
            CardType::Event => self.react_to_event(next, controller, card),
            CardType::Stage | CardType::Leader => next,
        }
    }

    pub(super) fn remember(&self, mut state: GameState, what: TurnEvent, seat: Seat, card: &Card) -> GameState {
        if self.catalog.remembers.contains(&what) {
            let memory = TurnMemory { what, seat, card_id: card.id.text().into(), cost: self.catalog.card(card.card).cost.unwrap_or(0) };
            if !state.remembered.contains(&memory) {
                state.remembered.push(memory);
            }
        }
        state
    }

    pub(super) fn react_to_event(&self, state: GameState, controller: Seat, card: &Card) -> GameState {
        // Dart shows the state before it remembers, which finds the same cards.
        let next = self.remember(state, TurnEvent::EventPlayed, controller, card);
        self.react_here(next, AbilityTrigger::OnEventPlayed, vec![card.id], |_| {})
    }

    /// Reacts to the characters that are in `before` and not in `after`.
    pub(super) fn react_to_leaving(&self, before: &GameState, after: GameState, effect_of: Option<Seat>) -> GameState {
        if !self.catalog.uses_trigger(AbilityTrigger::OnCharacterLeft) {
            return after;
        }
        let mut left = Vec::new();
        for seat in [before.active_player, before.active_player.opponent()] {
            for card in &before.board(seat).characters {
                if after.find_in_play(card.id).is_none() {
                    left.push((card.id, after.boards.iter().any(|board| board.hand.iter().any(|other| other.id == card.id))));
                }
            }
        }
        left.into_iter().fold(after, |next, (id, is_in_hand)| {
            let mut event = Happening::new(before, vec![id]);
            event.effect_of = effect_of;
            event.is_in_hand = is_in_hand;
            self.react(next, AbilityTrigger::OnCharacterLeft, &event)
        })
    }

    pub(super) fn react_to_hand_trashed(&self, before: &GameState, after: GameState, ids: &[Iid], source: Iid, effect_of: Seat) -> GameState {
        let counts = SEATS.map(|seat| before.board(seat).hand.iter().filter(|card| ids.contains(&card.id)).count() as i64);
        if counts == [0, 0] {
            return after;
        }
        let seen = if self.catalog.uses_trigger(AbilityTrigger::OnHandTrashed) { Some(after.clone()) } else { None };
        let mut next = after;
        for seat in SEATS {
            let count = counts[seat.index()];
            if count > 0 {
                if self.catalog.remembers_trashed_hands && !next.hands_trashed.contains(&seat) {
                    next.hands_trashed.push(seat);
                }
                if let Some(seen) = &seen {
                    let mut event = Happening::new(seen, vec![source]);
                    event.effect_of = Some(effect_of);
                    event.whose = Some(seat);
                    event.count = count;
                    next = self.react(next, AbilityTrigger::OnHandTrashed, &event);
                }
            }
        }
        next
    }

    #[allow(clippy::too_many_arguments)]
    pub(super) fn removal(&self, state: &GameState, controller: Seat, source: Iid, ability_id: &Text, effect: &Step, target_ids: &[Iid], remaining: Vec<Step>) -> PendingRemoval {
        let leaving = match effect {
            // Nothing replaces what pays a cost.
            _ if effect.targeted().is_some_and(|aim| aim.target.only_ids.is_some()) => Vec::new(),
            Step::KoTarget(_) | Step::BounceToHand(_) | Step::BottomDeck(_) | Step::MoveCards(_) => {
                unique(target_ids.iter().copied().filter(|id| state.find_in_play(*id).is_some()))
            }
            Step::RestTarget { .. } => unique(target_ids.iter().copied().filter(|id| state.find_in_play(*id).is_some_and(|(_, card)| !card.rested))),
            _ => Vec::new(),
        };
        PendingRemoval {
            moved: state.moved,
            controller,
            source,
            ability_id: ability_id.clone(),
            effect: Some(effect.clone()),
            target_ids: target_ids.to_vec(),
            leaving,
            offered: Vec::new(),
            remaining_effects: remaining,
            is_damage: false,
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub(super) fn damage(&self, state: &GameState, seat: Seat, controller: Seat, source: Iid, ability_id: &Text, effect: Option<Step>, remaining: Vec<Step>) -> PendingRemoval {
        let leader = state.board(seat).leader.id;
        PendingRemoval {
            moved: state.moved,
            controller,
            source,
            ability_id: ability_id.clone(),
            effect,
            target_ids: vec![leader],
            leaving: vec![leader],
            offered: Vec::new(),
            remaining_effects: remaining,
            is_damage: true,
        }
    }

    /// `state` waiting for what may happen instead of `removal`, if anything
    /// may.
    pub(super) fn offer_instead(&self, state: &GameState, removal: PendingRemoval) -> Option<GameState> {
        // What a replacement removes is part of what it replaces, so it does
        // not answer that again.
        let mut part = removal;
        for whole in &state.pending_removals {
            part = part.offering(&whole.offered);
        }
        self.replacement_for(state, &part)?;
        let mut next = state.clone();
        next.unseen().pending_removals.push(part);
        Some(next)
    }

    /// The next ability that can replace how a card leaves play, for all
    /// cards that it is about. Those of the card itself come first, then
    /// those of the turn player.
    fn replacement_for(&self, state: &GameState, removal: &PendingRemoval) -> Option<PendingTrigger> {
        let replacements = removal.replacements();
        if !replacements.iter().any(|trigger| self.catalog.uses_trigger(*trigger)) {
            return None;
        }
        let saved_by = if removal.is_damage {
            None
        } else if removal.effect.is_none() {
            Some(CardKeyword::BattleProof)
        } else if removal.is_ko() {
            Some(CardKeyword::Steadfast)
        } else {
            None
        };
        // What can replace that the card `id` leaves.
        let replacing = |id: &Iid| -> Vec<PendingTrigger> {
            let Some((owner, card)) = state.find_in_play(*id).filter(|_| removal.leaving.contains(id)) else { return Vec::new() };
            // It may have paid for another one.
            if matches!(removal.effect, Some(Step::RestTarget { .. })) && card.rested || self.is_saved(state, card, saved_by) {
                return Vec::new();
            }
            let mut event = Happening::new(state, vec![*id]);
            if removal.effect.is_some() {
                event.effect_of = Some(removal.controller);
                event.character_of = self.character_behind(state, removal.source, &removal.ability_id);
            }
            event.whose = removal.is_damage.then_some(owner);
            event.in_battle = removal.effect.is_none();
            event.is_ko = removal.is_ko();
            let mut all = Vec::new();
            for seat in [state.active_player, state.active_player.opponent()] {
                for timing in &replacements {
                    all.extend(self.collect_board_triggers(state, seat, *timing, Some(&event)));
                }
            }
            let (own, others): (Vec<_>, Vec<_>) = all.into_iter().partition(|t| t.source == *id);
            own.into_iter().chain(others).filter(|trigger| !removal.offered.contains(&replacement_key(*id, trigger))).collect()
        };
        for (i, id) in removal.target_ids.iter().enumerate() {
            if let Some(mut trigger) = replacing(id).into_iter().next() {
                // Once is enough for all that leave together.
                trigger.saves_too = removal.target_ids[i + 1..]
                    .iter()
                    .copied()
                    .filter(|other| replacing(other).iter().any(|same| trigger.does_the_same_as(same)))
                    .collect();
                return Some(trigger);
            }
        }
        None
    }

    pub(super) fn resolve_removal(&self, mut state: GameState) -> GameState {
        let removal = state.pending_removals.last().expect("a removal").clone();
        if let Some(trigger) = self.replacement_for(&state, &removal) {
            let keys: Vec<String> = trigger.all_saved().into_iter().map(|id| replacement_key(id, &trigger)).collect();
            *state.unseen().pending_removals.last_mut().unwrap() = removal.offering(&keys);
            let ask = trigger.optional;
            return self.resolve_trigger(state, trigger, ask);
        }
        // It may have paid for another one.
        let ids: Vec<Iid> = removal.target_ids.iter().copied().filter(|id| !removal.leaving.contains(id) || state.find_in_play(*id).is_some()).collect();
        state.unseen().pending_removals.pop();
        state.unseen().moved = removal.moved;
        let next = state;
        if removal.is_damage {
            return match &removal.effect {
                Some(Step::DealDamage { owner, count, .. }) => {
                    let mut effects = Vec::new();
                    if !ids.is_empty() {
                        effects.push(Step::DealDamage { owner: *owner, count: *count, is_certain: true });
                    }
                    effects.extend(removal.remaining_effects);
                    self.execute_effect_queue(next, removal.controller, removal.source, &removal.ability_id, effects)
                }
                _ if ids.is_empty() => next,
                _ => self.hit_leader(next),
            };
        }
        if let Some(effect) = &removal.effect {
            let applied = self.apply_targeted_effect(next, removal.controller, removal.source, &removal.ability_id, effect, &ids);
            return self.execute_effect_queue(applied, removal.controller, removal.source, &removal.ability_id, removal.remaining_effects);
        }
        self.ko_in_battle(next, &ids)
    }

    pub(super) fn board_position(&self, state: &GameState, seat: Seat, id: Iid) -> i64 {
        let board = state.board(seat);
        if board.leader.id == id {
            0
        } else if let Some(index) = board.characters.iter().position(|card| card.id == id) {
            index as i64 + 1
        } else if board.stage.as_ref().is_some_and(|stage| stage.id == id) {
            100
        } else {
            999
        }
    }

    pub(super) fn resolve_next_trigger(&self, mut state: GameState) -> GameState {
        let first = &state.pending_triggers[0];
        // Where in the queue those are that can happen now, in any order.
        let together: Vec<usize> = if first.is_next {
            Vec::new()
        } else {
            state
                .pending_triggers
                .iter()
                .take_while(|t| t.controller == first.controller && !t.is_next)
                .enumerate()
                .filter(|(_, t)| !self.is_skipped(&state, t))
                .map(|(i, _)| i)
                .collect()
        };
        let chosen: Vec<&PendingTrigger> = together.iter().map(|i| &state.pending_triggers[*i]).collect();
        if order_matters(&chosen) {
            let others = chosen[1..].iter().map(|t| (*t).clone()).collect();
            let trigger = state.unseen().pending_triggers.remove(together[0]);
            state.unseen().prompt = Some(Prompt::ConfirmAbility { trigger, others });
            return state;
        }
        // Another one may still make those possible that are not.
        let next = state.unseen().pending_triggers.remove(together.first().copied().unwrap_or(0));
        let ask = next.optional;
        self.resolve_trigger(state, next, ask)
    }

    fn is_skipped(&self, state: &GameState, trigger: &PendingTrigger) -> bool {
        let in_play = state.find_in_play(trigger.source).map(|(_, card)| card);
        let requires_in_play = !trigger.delayed
            && !matches!(trigger.trigger, AbilityTrigger::OnKo | AbilityTrigger::LifeTrigger | AbilityTrigger::Counter | AbilityTrigger::OnPlay);
        if requires_in_play && in_play.is_none() {
            return true;
        }
        let out_of_play = Card::new(trigger.source, trigger.source_card);
        let source = in_play.unwrap_or(&out_of_play);
        requires_in_play && source.attached_energy < trigger.energy_required
            // Unless another card gave it.
            || in_play.is_some() && !trigger.delayed && trigger.source_card == source.card && state.has_keyword(source, CardKeyword::Silenced, self.catalog)
            || trigger.once_per_turn && source.used.contains(&trigger.ability_id)
            || !state.conditions_met(trigger.controller, &trigger.conditions, self.catalog, source.id)
            || self.can_pay_costs(state, trigger.controller, source, &trigger.costs).is_some()
    }

    pub(super) fn resolve_trigger(&self, state: GameState, trigger: PendingTrigger, ask: bool) -> GameState {
        let mut next = state;
        if self.is_skipped(&next, &trigger) {
            if next.mark.is_some() {
                self.note(&next, trigger.source_card, &trigger.ability_id, &self.why_skipped(&next, &trigger));
            }
            return next;
        }
        let in_play = next.find_in_play(trigger.source).map(|(_, card)| card.clone());
        let is_in_play = in_play.is_some();
        let source = in_play.unwrap_or_else(|| Card::new(trigger.source, trigger.source_card));
        if ask {
            next.unseen().prompt = Some(Prompt::ConfirmAbility { trigger, others: Vec::new() });
            return next;
        }
        if trigger.saves.is_some() {
            let last = next.unseen().pending_removals.last_mut().expect("the removal that this replaces");
            *last = last.sparing(&trigger.all_saved());
        }
        if trigger.once_per_turn && is_in_play {
            if let Some(card) = next.card_in_play_mut(trigger.controller, source.id) {
                if !card.used.contains(&trigger.ability_id) {
                    card.used.push(trigger.ability_id.clone());
                }
            }
        }
        crate::seen_ability!(self.catalog.card(trigger.source_card).id, trigger.ability_id);
        #[cfg(feature = "coverage")]
        for cost in &trigger.costs {
            crate::seen_part!("cost", cost.to_json());
        }
        #[cfg(feature = "coverage")]
        for condition in &trigger.conditions {
            crate::seen_part!("condition", condition.to_json());
        }
        let mut effects = self.chosen_costs(&next, trigger.controller, &source, &trigger.costs, &trigger.effects);
        next = self.pay_costs(next, trigger.controller, &source, &trigger.costs);
        next = self.log(next, |next| {
            let is_public = is_in_play || SEATS.iter().any(|seat| next.board(*seat).trash.iter().any(|card| card.id == source.id));
            let happened = |card: CardId| format!("{} of {} happened.", self.ability_name_of(trigger.trigger), self.catalog.card(card).name_with_id);
            Entry {
                source: is_public.then_some(source.id),
                hidden: (!is_public).then(|| happened(source.card)),
                hidden_for: Some(trigger.controller),
                ability_id: is_public.then(|| trigger.ability_id.clone()),
                ..Entry::new(
                    trigger.controller,
                    "abilityTriggered",
                    "ability",
                    if is_public { happened(trigger.source_card) } else { format!("{} used an ability.", up(trigger.controller)) },
                )
            }
        });
        effects.extend(trigger.effects);
        self.execute_effect_queue(next, trigger.controller, trigger.source, &trigger.ability_id, effects)
    }
}

fn order_matters(triggers: &[&PendingTrigger]) -> bool {
    if triggers.len() < 2 {
        return false;
    }
    if triggers.iter().any(|t| t.optional) {
        return true;
    }
    let first = triggers[0];
    if triggers.iter().all(|t| t.source_card == first.source_card && t.ability_id == first.ability_id) {
        return false;
    }
    // Active or rested matters if only one is left.
    let mut gained: Vec<bool> = Vec::new();
    !triggers.iter().all(|t| {
        t.costs.is_empty()
            && t.conditions.is_empty()
            && t.effects.iter().all(|step| match step {
                Step::Draw { up_to, up_to_hand, per, .. } => !up_to && up_to_hand.is_none() && per.is_none(),
                Step::AddEnergy { active, up_to, .. } => {
                    if !up_to && !gained.contains(active) {
                        gained.push(*active);
                    }
                    !up_to && gained.len() == 1
                }
                _ => false,
            })
    })
}

fn replacement_key(saved: Iid, trigger: &PendingTrigger) -> String {
    format!("{} {} {}", saved.text(), trigger.source.text(), trigger.ability_id)
}
