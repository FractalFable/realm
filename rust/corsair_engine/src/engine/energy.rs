//! `engine/energy.dart`: Energy that effects move.

use super::*;

impl Engine<'_> {
    /// Where `seat` can take Energy from: `Iid::RESTED_ENERGY`,
    /// `Iid::ACTIVE_ENERGY`, and the cards with Energy on them.
    pub(super) fn energy_sources(&self, state: &GameState, seat: Seat, active_only: bool, attached_only: bool) -> Vec<Iid> {
        let board = state.board(seat);
        let mut sources = Vec::new();
        if active_only {
            if board.active_energy > 0 {
                sources.push(Iid::ACTIVE_ENERGY);
            }
            return sources;
        }
        if !attached_only {
            if board.rested_energy > 0 {
                sources.push(Iid::RESTED_ENERGY);
            }
            if board.active_energy > 0 {
                sources.push(Iid::ACTIVE_ENERGY);
            }
        }
        sources.extend(std::iter::once(&board.leader).chain(&board.characters).filter(|card| card.attached_energy > 0).map(|card| card.id));
        sources
    }

    pub(super) fn attachable(&self, state: &GameState, step: &AttachEnergy, target: Iid) -> i64 {
        let Some((seat, _)) = state.find_in_play(target) else { return 0 };
        let board = state.board(seat);
        match step.from {
            Some(Countable::ActiveEnergy) => board.active_energy,
            Some(Countable::RestedEnergy) => board.rested_energy,
            Some(Countable::AttachedEnergy) => {
                std::iter::once(&board.leader).chain(&board.characters).filter(|card| card.id != target).map(|card| card.attached_energy).sum()
            }
            _ => board.active_energy + board.rested_energy,
        }
    }

    pub(super) fn attach_targets(&self, state: &GameState, controller: Seat, step: &AttachEnergy, source: Iid, count: i64) -> Vec<Iid> {
        state.find_targets(controller, &step.target, self.catalog, source).into_iter().filter(|id| self.attachable(state, step, *id) >= count).collect()
    }

    pub(super) fn attached_on(&self, board: &Board) -> i64 {
        std::iter::once(&board.leader).chain(&board.characters).map(|card| card.attached_energy).sum()
    }

    pub(super) fn return_energy(&self, mut state: GameState, seat: Seat, from: Iid, detaches: bool) -> GameState {
        if let Some(card) = state.card_in_play_mut(seat, from) {
            card.attached_energy -= 1;
        }
        let board = state.board_mut(seat);
        board.energy_deck += i64::from(!detaches);
        board.active_energy -= i64::from(from == Iid::ACTIVE_ENERGY);
        board.rested_energy += i64::from(detaches) - i64::from(from == Iid::RESTED_ENERGY);
        state
    }

    pub(super) fn attached(&self, mut state: GameState, controller: Seat, seat: Seat, target: Iid, count: i64) -> GameState {
        if let Some(card) = state.card_in_play_mut(seat, target) {
            card.attached_energy += count;
        }
        self.log(state, |state| Entry {
            targets: vec![target],
            explains_energy: true,
            ..Entry::new(
                controller,
                "energyAttached",
                "energy",
                format!(
                    "{} attached {count} {} to {}.",
                    up(controller),
                    self.rules().energy_word,
                    self.catalog.card(state.find_in_play(target).expect("the card").1.card).name_with_id
                ),
            )
        })
    }

    pub(super) fn react_to_attached(&self, state: GameState, id: Iid) -> GameState {
        self.react_to_attached_by(state, id, None)
    }

    pub(super) fn react_to_attached_by(&self, state: GameState, id: Iid, effect_of: Option<Seat>) -> GameState {
        self.react_here(state, AbilityTrigger::OnEnergyAttached, vec![id], |event| event.effect_of = effect_of)
    }

    pub(super) fn react_to_energy(&self, state: GameState, seat: Seat, count: i64, effect_of: Seat) -> GameState {
        if count < 1 {
            return state;
        }
        self.react_here(state, AbilityTrigger::OnEnergyReturned, Vec::new(), |event| {
            event.effect_of = Some(effect_of);
            event.whose = Some(seat);
            event.count = count;
        })
    }
}
