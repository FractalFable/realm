//! `engine/life.dart`: Life cards, and what reacts to losing them.

use super::*;

pub(super) fn face_down(card: &Card) -> Card {
    Card { face_up: false, ..card.clone() }
}

/// Dart's `_fromOwnLife`.
pub(super) fn from_own_life(count: i64, to: CardDestination, or_bottom: bool) -> MoveCards {
    MoveCards {
        aim: Aim::new(TargetFilter::new(TargetOwner::Me, TargetZone::Life), count, count),
        to,
        face_up: false,
        or_bottom,
        by_opponent: false,
        by_chance: false,
        chosen_id: None,
        from_bottom: false,
    }
}

/// From which ends of its Life `board` can turn `count` cards. `true` is the
/// bottom. Dart's `_turnable`.
pub(super) fn turnable(board: &Board, count: i64, face_up: bool, or_bottom: bool) -> Vec<bool> {
    let life = &board.life;
    let count = count.max(0) as usize;
    let mut ends = Vec::new();
    if life.len() >= count {
        for bottom in [false, true] {
            if bottom && !(or_bottom && life.len() > count) {
                continue;
            }
            let part = if bottom { &life[life.len() - count..] } else { &life[..count] };
            if !part.iter().any(|card| card.face_up == face_up) {
                ends.push(bottom);
            }
        }
    }
    ends
}

impl Engine<'_> {
    pub(super) fn deal_initial_life(&self, mut state: GameState, seat: Seat) -> GameState {
        let leader = self.catalog.card(state.board(seat).leader.card);
        let count = self.rules().life_amount.unwrap_or_else(|| leader.life.expect("a leader has life")) as usize;
        let board = state.board_mut(seat);
        // What came into play before may have put some there.
        let cards: Vec<Card> = board.deck.drain(..count).collect();
        board.life.extend(cards);
        state
    }

    pub(super) fn hand_from_life(&self, state: &GameState, seat: Seat, card: &Card) -> CardDestination {
        if card.face_up {
            self.catalog.hand_from_face_up_life(self.catalog.card(state.board(seat).leader.card))
        } else {
            CardDestination::Hand
        }
    }

    pub(super) fn take_next_life(&self, state: GameState) -> GameState {
        let battle = state.battle.as_ref().expect("a battle");
        let (defender, attacker, remaining) = (battle.defender_seat, battle.attacker, battle.remaining_leader_damage);
        let after_damage = |next: GameState| self.react_here(next, AbilityTrigger::OnAttackDamage, vec![attacker], |event| event.in_battle = true);
        if state.board(defender).life.is_empty() {
            let mut next = state;
            next.battle.as_mut().unwrap().remaining_leader_damage = 0;
            return after_damage(next);
        }
        let top = state.board(defender).life[0].clone();
        let to = self.hand_from_life(&state, defender, &top);
        // It stays face up for as long as that says where it goes.
        let top_life = if to == CardDestination::Hand { face_down(&top) } else { top.clone() };
        let has_banish = state.find_in_play(attacker).is_some_and(|(_, card)| state.has_keyword(card, CardKeyword::Banish, self.catalog));
        let mut next = state.clone();
        next.board_mut(defender).life.remove(0);
        next.battle.as_mut().unwrap().remaining_leader_damage = remaining - 1;
        next = self.react_to_life_lost_in(&state, next, std::slice::from_ref(&top_life), None, true);
        next = self.react_to_damage(next, defender, None);
        if remaining == 1 {
            next = after_damage(next);
        }
        if has_banish {
            next.board_mut(defender).trash.push(face_down(&top_life));
            return next;
        }
        if self.catalog.card(top_life.card).has_ability_for(AbilityTrigger::LifeTrigger) {
            next.unseen().prompt = Some(Prompt::LifeTrigger { player: defender, life_card: top, effect_of: None });
            return next;
        }
        let board = next.board_mut(defender);
        put(board, top, to, false);
        if to == CardDestination::Hand {
            self.react_to_life_in_hand(next, defender, None)
        } else {
            next
        }
    }

    pub(super) fn turn_life(&self, mut state: GameState, seat: Seat, count: i64, face_up: bool, bottom: bool) -> GameState {
        let life = &mut state.board_mut(seat).life;
        let length = life.len() as i64;
        for (i, card) in life.iter_mut().enumerate() {
            let i = i as i64;
            if if bottom { i >= length - count } else { i < count } {
                card.face_up = face_up;
            }
        }
        state
    }

    pub(super) fn react_to_life_lost(&self, before: &GameState, after: GameState, cards: &[Card], effect_of: Option<Seat>) -> GameState {
        self.react_to_life_lost_in(before, after, cards, effect_of, false)
    }

    pub(super) fn react_to_life_lost_in(&self, before: &GameState, after: GameState, cards: &[Card], effect_of: Option<Seat>, in_battle: bool) -> GameState {
        let mut event = Happening::new(before, unique(cards.iter().map(|card| card.id)));
        event.effect_of = effect_of;
        event.in_battle = in_battle;
        let mut next = after;
        for seat in SEATS {
            let board = before.board(seat);
            if board.life.iter().any(|life| cards.iter().any(|card| card.id == life.id)) {
                // Both players see what is remembered, so it names the Leader
                // and not the Life card.
                next = self.remember(next, TurnEvent::LifeLost, seat, &board.leader);
            }
        }
        self.react(next, AbilityTrigger::OnLifeLost, &event)
    }

    pub(super) fn react_to_damage(&self, state: GameState, seat: Seat, effect_of: Option<Seat>) -> GameState {
        self.react_here(state, AbilityTrigger::OnDamage, Vec::new(), |event| {
            event.effect_of = effect_of;
            event.in_battle = effect_of.is_none();
            event.whose = Some(seat);
        })
    }

    pub(super) fn react_to_life_in_hand(&self, state: GameState, seat: Seat, effect_of: Option<Seat>) -> GameState {
        self.react_here(state, AbilityTrigger::OnLifeLost, Vec::new(), |event| {
            event.effect_of = effect_of;
            event.in_battle = effect_of.is_none();
            event.to_hand_of = Some(seat);
        })
    }

    pub(super) fn is_life_trigger(&self, card: &Card, source: Iid, ability_id: &Text) -> bool {
        card.id == source && self.catalog.card(card.card).abilities.iter().any(|a| a.id == *ability_id && a.trigger == AbilityTrigger::LifeTrigger)
    }
}
