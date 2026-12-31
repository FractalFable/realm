//! `engine/main_phase.dart`: what the player whose turn it is does in a main
//! phase.

use super::*;

impl Engine<'_> {
    pub(super) fn apply_attach_energy(&self, state: &GameState, actor: Seat, target: Iid, amount: i64) -> EngineResult {
        use RuleErrorCode::*;
        if amount <= 0 {
            return refuse(InsufficientEnergy, "Must attach at least 1 Energy.");
        }
        let board = state.board(actor);
        if board.active_energy < amount {
            return refuse(InsufficientEnergy, "Not enough active Energy to attach.");
        }
        if board.leader.id != target && !board.characters.iter().any(|card| card.id == target) {
            return refuse(CardNotFound, "Target Leader or Character not found on your board.");
        }
        let mut next = state.clone();
        next.unseen().sequence += 1;
        let board = next.board_mut(actor);
        board.active_energy -= amount;
        let card = if board.leader.id == target { &mut board.leader } else { board.characters.iter_mut().find(|card| card.id == target).unwrap() };
        card.attached_energy += amount;
        let name = &self.catalog.card(card.card).name_with_id;
        next = self.log(next, |next| Entry {
            targets: vec![target],
            explains_energy: true,
            ..Entry::new(
                actor,
                "energyAttached",
                "energy",
                format!("{} attached {amount} {} to {name}{}.", up(actor), self.rules().energy_word, self.power_now(next, target)),
            )
        });
        Ok(self.react_to_attached(next, target))
    }

    pub(super) fn apply_play_card(&self, state: &GameState, actor: Seat, hand_id: Iid, trash_character: Option<Iid>) -> EngineResult {
        use RuleErrorCode::*;
        let rules = self.rules();
        let board = state.board(actor);
        let Some(index) = board.hand.iter().position(|card| card.id == hand_id) else {
            return refuse(CardNotFound, "Card not found in hand.");
        };
        let card = board.hand[index].clone();
        let def = self.catalog.card(card.card);
        if !state.may_play(actor, &card, self.catalog, true) {
            return refuse(AbilityUnavailable, format!("An effect keeps you from playing {} now.", def.name_with_id));
        }
        let cost = state.play_cost(actor, &card, self.catalog);
        if board.active_energy < cost {
            return refuse(InsufficientEnergy, format!("Need {cost} active Energy to play {}.", def.name_with_id));
        }
        let mut next = state.clone();
        next.unseen().sequence += 1;
        let board = next.board_mut(actor);
        board.active_energy -= cost;
        board.rested_energy += cost;
        board.hand.remove(index);
        board.seen_leaving(card.card);
        let played = |rested: bool| Card { turn_played: state.turn_number, rested, used: Vec::new(), ..card.clone() };
        match def.ctype {
            CardType::Character => {
                if board.characters.len() as i64 >= rules.max_characters {
                    let Some(trash_id) = trash_character.filter(|_| rules.full_board != FullBoard::Refuse) else {
                        let hint = if rules.full_board == FullBoard::Replace { "; choose a Character to trash." } else { "." };
                        return refuse(BoardFull, format!("Character area is full ({}){hint}", rules.max_characters));
                    };
                    let Some(at) = board.characters.iter().position(|other| other.id == trash_id) else {
                        return refuse(CardNotFound, "Overflow Character to trash was not found in play.");
                    };
                    let mut removed = board.characters.remove(at);
                    board.rested_energy += removed.attached_energy;
                    removed.attached_energy = 0;
                    removed.rested = false;
                    board.trash.push(removed);
                } else if trash_character.is_some() {
                    return refuse(InvalidTarget, "Cannot overflow-trash when Character area is not full.");
                }
                board.characters.push(played(state.leader_has(actor, CardKeyword::PlaysRested, self.catalog)));
            }
            CardType::Stage => {
                if let Some(mut old) = board.stage.replace(played(false)) {
                    old.rested = false;
                    board.trash.push(old);
                }
            }
            CardType::Event => {
                if !def.has_ability_for(AbilityTrigger::OnPlay) {
                    return refuse(WrongPhase, format!("{} is a Counter-only Event.", def.name_with_id));
                }
                board.trash.push(card.clone());
            }
            CardType::Leader => return refuse(CardNotFound, "Leaders cannot be played from hand."),
        }
        next = self.log(next, |_| Entry {
            source: Some(card.id),
            targets: trash_character.into_iter().collect(),
            explained: vec![card.id],
            explains_energy: true,
            ..Entry::new(actor, "cardPlayed", "play", format!("{} played {} for {cost} {}.", up(actor), def.name_with_id, rules.energy_word))
        });
        let used: Vec<KeywordModifier> = state.discounts_of(actor, &card, self.catalog).into_iter().cloned().collect();
        if !used.is_empty() {
            next.keyword_modifiers.retain(|m| !used.contains(m));
        }
        next = as_new_card(next, &card);
        next = self.react_to_leaving(state, next, None);
        // It was not there yet when it got its room.
        next.unseen().pending_triggers.retain(|t| t.trigger != AbilityTrigger::OnCharacterLeft || t.source != card.id);
        Ok(self.react_to_play(next, actor, &card, TargetZone::Hand, None, None))
    }

    pub(super) fn apply_activate_ability(&self, state: &GameState, actor: Seat, source: Iid, ability_id: &str) -> EngineResult {
        use RuleErrorCode::*;
        let Some((_, card)) = state.find_in_play(source).filter(|(seat, _)| *seat == actor) else {
            return refuse(CardNotFound, "Source card not found on your board.");
        };
        let card = card.clone();
        let def = self.catalog.card(card.card);
        let Some(ability) = def.abilities_for(AbilityTrigger::ActivateMain).iter().find(|ability| *ability.id == *ability_id) else {
            return refuse(AbilityUnavailable, "Matching [Activate: Main] ability not found.");
        };
        if let Some(refusal) = self.can_activate_ability(state, actor, &card, ability) {
            return Err(refusal);
        }
        let mut next = state.clone();
        next.unseen().sequence += 1;
        // Bots use a free ability only once, so that they come to an end.
        if ability.once_per_turn || ability.costs.is_empty() {
            if let Some(card) = next.card_in_play_mut(actor, card.id) {
                if !card.used.contains(&ability.id) {
                    card.used.push(ability.id.clone());
                }
            }
        }
        crate::seen_ability!(def.id, ability.id);
        #[cfg(feature = "coverage")]
        for cost in &ability.costs {
            crate::seen_part!("cost", cost.to_json());
        }
        #[cfg(feature = "coverage")]
        for condition in &ability.conditions {
            crate::seen_part!("condition", condition.to_json());
        }
        let mut effects = self.chosen_costs(&next, actor, &card, &ability.costs, &ability.effects);
        next = self.pay_costs(next, actor, &card, &ability.costs);
        next = self.log(next, |_| Entry {
            source: Some(card.id),
            ability_id: Some(ability.id.clone()),
            ..Entry::new(
                actor,
                "abilityActivated",
                "ability",
                format!("{} used {} of {}.", up(actor), self.ability_name_of(ability.trigger), self.catalog.card(card.card).name_with_id),
            )
        });
        effects.extend(ability.effects.iter().cloned());
        Ok(self.execute_effect_queue(next, actor, card.id, &ability.id, effects))
    }

    pub(super) fn can_activate_ability(&self, state: &GameState, actor: Seat, card: &Card, ability: &CardAbility) -> Option<RuleError> {
        use RuleErrorCode::*;
        let cannot = |code, message: String| Some(RuleError { code, message });
        if state.has_keyword(card, CardKeyword::Silenced, self.catalog) {
            return cannot(AbilityUnavailable, "An effect has turned off the abilities of this card.".into());
        }
        if card.attached_energy < ability.energy_required {
            return cannot(InsufficientEnergy, format!("Requires [Energy x{}] attached.", ability.energy_required));
        }
        if ability.once_per_turn && card.used.contains(&ability.id) {
            return cannot(AbilityUnavailable, "This [Once Per Turn] ability was already used this turn.".into());
        }
        if !state.conditions_met(actor, &ability.conditions, self.catalog, card.id) {
            return cannot(AbilityUnavailable, "Ability conditions are not met.".into());
        }
        self.can_pay_costs(state, actor, card, &ability.costs)
    }
}
