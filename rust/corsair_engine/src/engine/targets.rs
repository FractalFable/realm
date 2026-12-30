//! `engine/targets.dart`: the cards that a step can be about.

use super::*;

impl Engine<'_> {
    /// The cards that `effect` of `controller` can take. `effect` has to be
    /// one of Dart's `TargetedEffect`.
    pub(super) fn candidates(&self, state: &GameState, controller: Seat, effect: &Step, source: Iid) -> Vec<Iid> {
        let target = effect.targeted().expect("a step with targets").target;
        let mut found = state.find_targets(controller, target, self.catalog, source);
        if target.is_about_all() {
            found.retain(|id| state.fit_together(target, &[*id], self.catalog));
        }
        // A cost was checked before anything was paid.
        if target.only_ids.is_none() {
            found.retain(|id| !state.find_in_play(*id).is_some_and(|(owner, card)| state.resists(owner, card, effect, controller, self.catalog, source)));
        }
        match effect {
            Step::KoTarget(_) => {
                found.retain(|id| {
                    state.find_in_play(*id).is_some_and(|(_, card)| {
                        self.catalog.card(card.card).ctype == CardType::Character
                            && (target.only_ids.is_some() || !state.has_keyword(card, CardKeyword::Steadfast, self.catalog))
                    })
                });
                found
            }
            Step::SwapBasePower { second, first_id, .. } => {
                let seconds = if first_id.is_none() { state.find_targets(controller, second, self.catalog, source) } else { Vec::new() };
                found
                    .into_iter()
                    .filter(|id| {
                        Some(*id) != *first_id
                            && self.has_power(state, *id)
                            && (first_id.is_some() || seconds.iter().any(|other| other != id && self.has_power(state, *other)))
                    })
                    .collect()
            }
            Step::RedirectAttack { .. } => match &state.battle {
                Some(battle) if battle.defender_seat == controller && battle.step != BattleStep::Damage => {
                    found.into_iter().filter(|id| *id != battle.target).collect()
                }
                _ => Vec::new(),
            },
            Step::ActivateEvent { .. } => {
                let board = state.board(controller);
                board
                    .hand
                    .iter()
                    .map(|card| (card, true))
                    .chain(board.trash.iter().map(|card| (card, false)))
                    .filter(|(card, in_hand)| {
                        let def = self.catalog.card(card.card);
                        found.contains(&card.id)
                            && def.ctype == CardType::Event
                            && def.has_ability_for(AbilityTrigger::OnPlay)
                            && state.may_play(controller, card, self.catalog, *in_hand)
                    })
                    .map(|(card, _)| card.id)
                    .collect()
            }
            // A Leader never moves.
            Step::MoveCards(_) => found.into_iter().filter(|id| state.boards.iter().all(|board| board.leader.id != *id)).collect(),
            _ => found,
        }
    }

    fn has_power(&self, state: &GameState, id: Iid) -> bool {
        state.find_in_play(id).is_some_and(|(_, card)| state.base_power(card, self.catalog).is_some())
    }

    /// `candidates` if the step takes them without asking.
    pub(super) fn without_choice(&self, effect: &Step, candidates: &[Iid]) -> bool {
        let aim = effect.targeted().expect("a step with targets");
        aim.all
            // They were chosen before.
            || aim.target.chosen_ids.is_some()
            || candidates.len() as i64 <= aim.min
            // A swap could make things worse for the player.
            || self.rules().takes_only_target && candidates.len() == 1 && aim.max == 1 && !matches!(effect, Step::SwapBasePower { .. })
    }

    /// The most that a counted step can do now. `None` for steps that attach.
    pub(super) fn most_of(&self, state: &GameState, controller: Seat, step: &Step) -> Option<i64> {
        let of = |owner: TargetOwner| state.board(if owner == TargetOwner::Me { controller } else { controller.opponent() });
        let (count, there) = match step {
            Step::AddEnergy { count, owner, .. } => (*count, of(*owner).energy_deck),
            Step::SetEnergyActive { count, .. } => (*count, of(TargetOwner::Me).rested_energy),
            Step::RestEnergyCards { count, owner, .. } => (*count, of(*owner).active_energy),
            Step::TrashTopLife { count, target_owner, .. } => (*count, of(*target_owner).life.len() as i64),
            Step::RecoverLife { count, .. } => (*count, of(TargetOwner::Me).deck.len() as i64),
            Step::Draw { count, owner, .. } => (*count, of(*owner).deck.len() as i64),
            _ => return None,
        };
        Some(count.min(there))
    }

    /// The seat of the card `id` if it is where `target` looks.
    pub(super) fn where_chosen(&self, state: &GameState, target: &TargetFilter, id: Iid) -> Option<Seat> {
        let (seat, _) = self.find_card(state, id)?;
        let board = state.board(seat);
        let among = |cards: &[Card]| cards.iter().any(|card| card.id == id);
        let there = if among(&board.hand) {
            target.zones().any(|zone| zone == TargetZone::Hand)
        } else if among(&board.trash) {
            target.zones().any(|zone| zone == TargetZone::Trash)
        } else {
            target.zones().any(|zone| zone != TargetZone::Hand && zone != TargetZone::Trash)
        };
        there.then_some(seat)
    }

    /// The card `id` in a hand, a trash, or in play.
    pub(super) fn find_card(&self, state: &GameState, id: Iid) -> Option<(Seat, Card)> {
        for seat in SEATS {
            let board = state.board(seat);
            if let Some(card) = board.hand.iter().chain(&board.trash).chain(board.in_play()).find(|card| card.id == id) {
                return Some((seat, card.clone()));
            }
        }
        None
    }

    fn cards_of(&self, state: &GameState, ids: &[Iid]) -> Vec<Card> {
        ids.iter()
            .filter_map(|id| {
                self.find_card(state, *id).map(|(_, card)| card).or_else(|| {
                    SEATS.iter().flat_map(|seat| state.board(*seat).life.iter().chain(&state.board(*seat).deck)).find(|card| card.id == *id).cloned()
                })
            })
            .collect()
    }

    /// The seat of the Character whose ability this is, if it is one.
    pub(super) fn character_behind(&self, state: &GameState, source: Iid, ability_id: &Text) -> Option<Seat> {
        let (owner, card) = self.find_card(state, source)?;
        (self.catalog.card(card.card).ctype == CardType::Character && !self.is_life_trigger(&card, source, ability_id)).then_some(owner)
    }

    pub(super) fn with_chosen(&self, state: &GameState, steps: &[Step], ids: &[Iid]) -> Vec<Step> {
        let cards = self.cards_of(state, ids);
        let mut colors = Vec::new();
        for card in &cards {
            for color in &self.catalog.card(card.card).colors {
                if !colors.contains(color) {
                    colors.push(*color);
                }
            }
        }
        with_chosen(steps, ids, cards.iter().map(|card| state.effective_cost(card, self.catalog)).sum(), &colors)
    }

    pub(super) fn with_paid(&self, state: &GameState, steps: &[Step], ids: &[Iid]) -> Vec<Step> {
        let mut names: Vec<Text> = Vec::new();
        for card in self.cards_of(state, ids) {
            for name in &self.catalog.card(card.card).names {
                if !names.contains(name) {
                    names.push(name.clone());
                }
            }
        }
        with_paid(steps, ids.len() as i64, ids, &names)
    }

    pub(super) fn find_to_play(&self, state: &GameState, controller: Seat, target: &TargetFilter, id: Iid) -> Option<Card> {
        let board = state.board(controller);
        let among = |cards: &[Card]| cards.iter().find(|card| card.id == id).cloned();
        match target.zone {
            TargetZone::Life => among(&board.life),
            // One that a search has found is in the hand by now.
            TargetZone::DeckTop => among(&board.hand).or_else(|| among(&board.deck)),
            _ => self.find_card(state, id).map(|(_, card)| card),
        }
    }

    /// Those of `ids` that the step `PlayCard` with `target` can put into
    /// play.
    pub(super) fn playable(&self, state: &GameState, controller: Seat, ids: &[Iid], target: &TargetFilter, source: Iid, ability_id: Option<&Text>) -> Vec<Iid> {
        ids.iter()
            .copied()
            .filter(|id| {
                self.find_to_play(state, controller, target, *id).is_some_and(|card| {
                    let from_hand = self.origin_of(state, controller, &card, target, source, ability_id) == TargetZone::Hand;
                    self.can_put_into_play(state, controller, &card, from_hand, 0)
                })
            })
            .collect()
    }
}

/// The first `limit` ways to take `k` of `items`, in their order.
pub(super) fn target_combinations(items: &[Iid], k: usize, limit: usize) -> Vec<Vec<Iid>> {
    fn walk(items: &[Iid], k: usize, limit: usize, start: usize, current: &mut Vec<Iid>, out: &mut Vec<Vec<Iid>>) {
        if out.len() >= limit {
            return;
        }
        if current.len() == k {
            out.push(current.clone());
            return;
        }
        let mut i = start;
        while i + (k - current.len()) <= items.len() {
            current.push(items[i]);
            walk(items, k, limit, i + 1, current, out);
            current.pop();
            if out.len() >= limit {
                return;
            }
            i += 1;
        }
    }
    let mut out = Vec::new();
    walk(items, k, limit, 0, &mut Vec::new(), &mut out);
    out
}

/// Whether what `step` moves is counted from zero. Dart's `_startsToMove`.
pub(super) fn starts_to_move(step: &Step) -> bool {
    match step {
        Step::MoveCards(moving) => moving.chosen_id.is_none(),
        Step::KoTarget(_)
        | Step::KoAll { .. }
        | Step::BounceToHand(_)
        | Step::BottomDeck(_)
        | Step::ReturnFromTrash(_)
        | Step::TrashDownTo { .. }
        | Step::TrashTopLife { .. }
        | Step::TrashFaceUpLife
        | Step::Draw { .. }
        | Step::DrawThenTrash { .. } => true,
        _ => false,
    }
}
