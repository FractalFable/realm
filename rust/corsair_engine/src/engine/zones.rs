//! `engine/zones.dart`: cards on their way from one place to another.

use super::*;

/// `card` as it is in a place where nothing of the field stays on it.
fn reset(card: &Card, face_up: bool) -> Card {
    Card { id: card.id, card: card.card, rested: false, attached_energy: 0, turn_played: 0, face_up, used: Vec::new() }
}

/// Puts `card` at `to` of `board`. Dart's `_put`.
pub(super) fn put(board: &mut Board, card: Card, to: CardDestination, face_up: bool) {
    let was_shown = card.face_up;
    put_from(board, card, to, face_up, was_shown);
}

/// The same for a card that everybody knows if it `was_shown` before.
pub(super) fn put_from(board: &mut Board, card: Card, to: CardDestination, face_up: bool, was_shown: bool) {
    let moved = reset(&card, face_up && to.is_life());
    match to {
        CardDestination::Hand => {
            board.hand.push(moved);
            if was_shown {
                board.shown_in_hand.push(card.card);
            }
        }
        CardDestination::Trash => board.trash.push(moved),
        CardDestination::DeckTop | CardDestination::DeckTopOrBottom => board.deck.insert(0, moved),
        CardDestination::DeckBottom | CardDestination::DeckShuffled => board.deck.push(moved),
        CardDestination::LifeTop | CardDestination::LifeTopOrBottom => board.life.insert(0, moved),
        CardDestination::LifeBottom => board.life.push(moved),
    }
}

/// Dart's `_putAll`: the first of `cards` ends on top.
pub(super) fn put_all(board: &mut Board, cards: &[Card], place_of: impl Fn(&Card) -> CardDestination, face_up: bool) {
    let is_on_top = |card: &Card| matches!(place_of(card), CardDestination::DeckTop | CardDestination::LifeTop);
    let below = cards.iter().filter(|card| !is_on_top(card));
    let above = cards.iter().rev().filter(|card| is_on_top(card));
    for card in below.chain(above) {
        put(board, card.clone(), place_of(card), face_up);
    }
}

/// Takes `card` from wherever it is on the board of `owner`. Its Energy
/// comes back rested. Dart's `_take`.
pub(super) fn take(state: &mut GameState, owner: Seat, card: &Card) {
    let board = state.board_mut(owner);
    if board.hand.iter().any(|other| other.id == card.id) {
        board.seen_leaving(card.card);
    }
    for cards in [&mut board.hand, &mut board.trash, &mut board.life, &mut board.deck, &mut board.characters] {
        cards.retain(|other| other.id != card.id);
    }
    if board.stage.as_ref().is_some_and(|stage| stage.id == card.id) {
        board.stage = None;
    }
    board.rested_energy += card.attached_energy;
}

impl Engine<'_> {
    /// The steps that let the players order what `effect` put at the bottom
    /// of their decks.
    pub(super) fn to_order(&self, state: &GameState, controller: Seat, effect: &Step, ids: &[Iid]) -> Vec<Step> {
        if !matches!(effect, Step::BottomDeck(_)) && !matches!(effect, Step::MoveCards(step) if step.to == CardDestination::DeckBottom) {
            return Vec::new();
        }
        let mut steps = Vec::new();
        for owner in [TargetOwner::Me, TargetOwner::Opponent] {
            let seat = if owner == TargetOwner::Me { controller } else { controller.opponent() };
            let cards: Vec<&Card> = state.board(seat).deck.iter().rev().take_while(|card| ids.contains(&card.id)).collect();
            if cards.iter().any(|card| card.card != cards[0].card) {
                steps.push(Step::ArrangeCards { count: Some(cards.len() as i64), life: false, owner, stays_on_top: false, at_bottom: true, first_to_deck: false });
            }
        }
        steps
    }

    pub(super) fn move_pile(&self, state: GameState, controller: Seat, owner: Seat, step: &MoveCards) -> GameState {
        let is_life = step.aim.target.zone == TargetZone::Life;
        let mut next = state.clone();
        let board = next.board_mut(owner);
        let pile = if is_life { &mut board.life } else { &mut board.deck };
        let count = (step.aim.max.max(0) as usize).min(pile.len());
        let start = if step.from_bottom { pile.len() - count } else { 0 };
        let cards: Vec<Card> = pile.drain(start..start + count).collect();
        let place_of = |card: &Card| if is_life && step.to == CardDestination::Hand { self.hand_from_life(&state, owner, card) } else { step.to };
        put_all(board, &cards, place_of, step.face_up);
        next.unseen().moved = state.moved + count as i64;
        next = self.log(next, |_| {
            let is_open = cards.iter().all(|card| card.face_up || place_of(card) == CardDestination::Trash || step.face_up && step.to.is_life());
            let mut places: Vec<&str> = Vec::new();
            for card in &cards {
                let place = self.name_of(place_of(card));
                if !places.contains(&place) {
                    places.push(place);
                }
            }
            let (places, life) = (places.join(" and "), &self.rules().life_word);
            let names = self.names_of(&cards);
            Entry {
                hidden: if is_open {
                    None
                } else {
                    Some(format!("{} moved {names} from {} to {places}.", up(owner), if is_life { life } else { "the deck" }))
                },
                hidden_for: (step.to == CardDestination::Hand).then_some(owner),
                explained: cards.iter().map(|card| card.id).collect(),
                ..Entry::new(
                    controller,
                    "cardsMoved",
                    if is_life { "life" } else { "ability" },
                    format!(
                        "{} moved {count} {} card{} to {places}{}.",
                        up(owner),
                        if is_life { life } else { "deck" },
                        if count == 1 { "" } else { "s" },
                        if is_open { format!(": {names}") } else { String::new() }
                    ),
                )
            }
        });
        if !is_life || step.to.is_life() {
            return next;
        }
        let to_hand = step.to == CardDestination::Hand && cards.iter().any(|card| place_of(card) == CardDestination::Hand);
        let lost = self.react_to_life_lost(&state, next, &cards, Some(controller));
        if to_hand {
            self.react_to_life_in_hand(lost, owner, Some(controller))
        } else {
            lost
        }
    }

    pub(super) fn move_cards(&self, state: GameState, target_ids: &[Iid], to: CardDestination, face_up: bool) -> GameState {
        let mut next = state;
        // The card that is chosen first ends on top.
        let reversed = matches!(to, CardDestination::DeckTop | CardDestination::LifeTop);
        let ids: Vec<Iid> = if reversed { target_ids.iter().rev().copied().collect() } else { target_ids.to_vec() };
        for id in ids {
            let Some((owner, card)) = self.find_card(&next, id) else { continue };
            let among = |cards: &[Card]| cards.iter().any(|other| other.id == id);
            let before = next.board(owner);
            let was_shown = card.face_up || among(&before.trash) || before.in_play().any(|other| other.id == id);
            let is_seen = matches!(to, CardDestination::Hand | CardDestination::Trash) || face_up && to.is_life();
            let hides_one = !is_seen && among(&before.hand);
            take(&mut next, owner, &card);
            let board = next.board_mut(owner);
            put_from(board, card, to, face_up, was_shown);
            if hides_one {
                // It can be any card of the hand.
                board.shown_in_hand.clear();
            }
            if to == CardDestination::DeckShuffled {
                let mut rng = Rng { state: next.rng_state };
                rng.shuffle(&mut next.board_mut(owner).deck);
                next.unseen().rng_state = rng.state;
            }
        }
        next
    }

    /// Where the card comes from that `effect` plays.
    pub(super) fn origin_of(&self, state: &GameState, controller: Seat, card: &Card, target: &TargetFilter, source: Iid, ability_id: Option<&Text>) -> TargetZone {
        if ability_id.is_some_and(|ability_id| self.is_life_trigger(card, source, ability_id)) {
            TargetZone::Life
        } else if matches!(target.zone, TargetZone::DeckTop | TargetZone::Life) {
            target.zone
        } else if state.board(controller).hand.contains(card) {
            TargetZone::Hand
        } else {
            TargetZone::Trash
        }
    }

    pub(super) fn can_put_into_play(&self, state: &GameState, controller: Seat, card: &Card, from_hand: bool, others: i64) -> bool {
        state.may_play(controller, card, self.catalog, from_hand)
            && !(from_hand && state.has_keyword_where_it_is(card, CardKeyword::NotPlayedByEffects, self.catalog))
            && match self.catalog.card(card.card).ctype {
                CardType::Character => {
                    self.rules().full_board == FullBoard::Replace || state.board(controller).characters.len() as i64 + others < self.rules().max_characters
                }
                CardType::Stage => true,
                CardType::Leader | CardType::Event => false,
            }
    }

    pub(super) fn play_without_cost(&self, state: GameState, controller: Seat, card: &Card, rested: bool, from: TargetZone, character_of: Option<Seat>) -> GameState {
        let mut next = state.clone();
        take(&mut next, controller, card);
        if state.board(controller).life.contains(card) {
            next = self.react_to_life_lost(&state, next, std::slice::from_ref(card), Some(controller));
        }
        let def = self.catalog.card(card.card);
        let played = Card {
            id: card.id,
            card: card.card,
            face_up: false,
            turn_played: next.turn_number,
            rested: rested || def.ctype == CardType::Character && next.leader_has(controller, CardKeyword::PlaysRested, self.catalog),
            attached_energy: 0,
            used: Vec::new(),
        };
        let board = next.board_mut(controller);
        if def.ctype == CardType::Stage {
            if let Some(mut old) = board.stage.replace(played.clone()) {
                old.rested = false;
                board.trash.push(old);
            }
        } else {
            board.characters.push(played.clone());
        }
        next = self.log(next, |_| Entry {
            source: Some(played.id),
            explained: vec![played.id],
            ..Entry::new(
                controller,
                "cardPlayed",
                "play",
                format!(
                    "{} played {}{}.",
                    up(controller),
                    def.name_with_id,
                    match from {
                        TargetZone::Hand => " from hand".to_string(),
                        TargetZone::Trash => format!(" from {}", self.rules().trash_word),
                        TargetZone::Life => format!(" from {}", self.rules().life_word),
                        TargetZone::DeckTop => " from the deck".to_string(),
                        _ => String::new(),
                    }
                ),
            )
        });
        next = as_new_card(next, &played);
        self.react_to_play(next, controller, &played, from, Some(controller), character_of)
    }

    pub(super) fn return_cards_from_trash_to_hand(&self, mut state: GameState, target_ids: &[Iid]) -> GameState {
        for id in target_ids {
            for board in &mut state.boards {
                if let Some(index) = board.trash.iter().position(|card| card.id == *id) {
                    let card = board.trash.remove(index);
                    board.shown_in_hand.push(card.card);
                    board.hand.push(card);
                    break;
                }
            }
        }
        state
    }

    pub(super) fn play_characters_from_trash(&self, state: GameState, controller: Seat, target_ids: &[Iid], character_of: Option<Seat>) -> GameState {
        let mut next = state;
        for id in target_ids {
            let board = next.board(controller);
            if board.characters.len() as i64 >= self.rules().max_characters {
                break;
            }
            let Some(index) = board.trash.iter().position(|card| card.id == *id) else { continue };
            let rested = next.leader_has(controller, CardKeyword::PlaysRested, self.catalog);
            let turn = next.turn_number;
            let board = next.board_mut(controller);
            let mut played = board.trash.remove(index);
            played.turn_played = turn;
            played.rested = rested;
            played.attached_energy = 0;
            played.used.clear();
            board.characters.push(played.clone());
            next = self.log(next, |_| Entry {
                source: Some(played.id),
                explained: vec![played.id],
                ..Entry::new(
                    controller,
                    "cardPlayed",
                    "play",
                    format!("{} played {} from {}.", up(controller), self.catalog.card(played.card).name_with_id, self.rules().trash_word),
                )
            });
            next = as_new_card(next, &played);
            next = self.react_to_play(next, controller, &played, TargetZone::Trash, Some(controller), character_of);
        }
        next
    }

    pub(super) fn trash_cards_from_hand(&self, mut state: GameState, controller: Seat, target_ids: &[Iid]) -> GameState {
        let board = state.board_mut(controller);
        let (trashed, kept): (Vec<Card>, Vec<Card>) = std::mem::take(&mut board.hand).into_iter().partition(|card| target_ids.contains(&card.id));
        board.hand = kept.into();
        for card in &trashed {
            board.seen_leaving(card.card);
        }
        board.trash.extend(trashed);
        state
    }

    pub(super) fn rest(&self, mut state: GameState, owner: Seat, id: Iid, effect_of: Option<Seat>, character_of: Option<Seat>) -> GameState {
        if state.find_in_play(id).is_none_or(|(_, card)| card.rested) {
            return state;
        }
        if let Some(card) = state.card_in_play_mut(owner, id) {
            card.rested = true;
        }
        self.react_here(state, AbilityTrigger::OnRested, vec![id], |event| {
            event.effect_of = effect_of;
            event.character_of = character_of;
            event.in_battle = effect_of.is_none();
        })
    }

    pub(super) fn is_saved(&self, state: &GameState, card: &Card, saved_by: Option<CardKeyword>) -> bool {
        match saved_by {
            None => false,
            Some(CardKeyword::BattleProof) => state.is_battle_proof(card, self.catalog),
            Some(keyword) => state.has_keyword(card, keyword, self.catalog),
        }
    }

    pub(super) fn ko_characters_batch(&self, state: GameState, target_ids: &[Iid], saved_by: Option<CardKeyword>, effect_of: Option<Seat>, in_battle: bool) -> GameState {
        let mut victims: Vec<(Seat, i64, Card)> = Vec::new();
        for id in unique(target_ids.iter().copied()) {
            let Some((seat, card)) = state.find_in_play(id) else { continue };
            if self.catalog.card(card.card).ctype != CardType::Character || self.is_saved(&state, card, saved_by) {
                continue;
            }
            victims.push((seat, self.board_position(&state, seat, id), card.clone()));
        }
        if victims.is_empty() {
            return state;
        }
        victims.sort_by_key(|(seat, position, _)| (i64::from(*seat != state.active_player), *position));
        let mut next = state.clone();
        for (seat, _, card) in &victims {
            next = self.remove_character_to_trash(next, *seat, card.id);
            next = self.remember(next, TurnEvent::CharacterKo, *seat, card);
            next = self.log(next, |_| Entry {
                targets: vec![card.id],
                explained: vec![card.id],
                ..Entry::new(*seat, "characterKo", "ko", format!("{}'s {} was K.O.'d.", up(*seat), self.catalog.card(card.card).name_with_id))
            });
        }
        let ko = |card: &Card| {
            let mut event = Happening::new(&state, vec![card.id]);
            event.effect_of = effect_of;
            event.in_battle = in_battle;
            event.is_ko = true;
            event
        };
        let mut queued = Vec::new();
        for (seat, _, card) in &victims {
            if !state.has_keyword(card, CardKeyword::Silenced, self.catalog) {
                queued.extend(self.collect_card_triggers(&next, *seat, card, AbilityTrigger::OnKo, Some(&ko(card))));
            }
        }
        next = enqueue(next, queued);
        for (_, _, card) in &victims {
            next = self.react(next, AbilityTrigger::OnCharacterKo, &ko(card));
            next = self.react(next, AbilityTrigger::OnCharacterLeft, &ko(card));
        }
        next
    }

    pub(super) fn remove_character_to_trash(&self, mut state: GameState, owner: Seat, id: Iid) -> GameState {
        let board = state.board_mut(owner);
        if let Some(index) = board.characters.iter().position(|card| card.id == id) {
            let mut removed = board.characters.remove(index);
            board.rested_energy += removed.attached_energy;
            removed.attached_energy = 0;
            removed.rested = false;
            board.trash.push(removed);
        }
        state
    }

    pub(super) fn move_character_to_zone(&self, mut state: GameState, owner: Seat, id: Iid, to_bottom_deck: bool) -> GameState {
        let board = state.board_mut(owner);
        if let Some(index) = board.characters.iter().position(|card| card.id == id) {
            let removed = board.characters.remove(index);
            board.rested_energy += removed.attached_energy;
            let moved = Card { face_up: removed.face_up, ..reset(&removed, false) };
            if to_bottom_deck {
                board.deck.push(moved);
            } else {
                board.shown_in_hand.push(moved.card);
                board.hand.push(moved);
            }
        }
        state
    }

    pub(super) fn draw_cards(&self, state: GameState, seat: Seat, count: i64, check_deck_out: bool) -> GameState {
        self.draw_cards_of(state, seat, count, check_deck_out, None)
    }

    pub(super) fn draw_cards_of(&self, mut state: GameState, seat: Seat, count: i64, check_deck_out: bool, effect_of: Option<Seat>) -> GameState {
        if count <= 0 {
            return state;
        }
        let board = state.board_mut(seat);
        let had = board.deck.len() as i64;
        let actual = count.min(had);
        let drawn: Vec<Card> = board.deck.drain(..actual as usize).collect();
        board.hand.extend(drawn);
        if effect_of.is_some() {
            state.unseen().moved = actual;
        }
        let failed = self.empty_deck_of(&state, seat) == EmptyDeck::LosesOnDraw && count > had;
        if check_deck_out && (failed || self.is_deck_out(&state, seat)) {
            return self.deck_out(state, seat);
        }
        if effect_of.is_some() && actual > 0 {
            self.react_here(state, AbilityTrigger::OnDraw, Vec::new(), |event| {
                event.effect_of = effect_of;
                event.whose = Some(seat);
                event.count = actual;
            })
        } else {
            state
        }
    }

    pub(super) fn empty_deck_of(&self, state: &GameState, seat: Seat) -> EmptyDeck {
        self.catalog.empty_deck_of(self.catalog.card(state.board(seat).leader.card))
    }

    pub(super) fn is_deck_out(&self, state: &GameState, seat: Seat) -> bool {
        state.board(seat).deck.is_empty() && matches!(self.empty_deck_of(state, seat), EmptyDeck::LosesAtOnce | EmptyDeck::Wins)
    }

    pub(super) fn deck_out(&self, state: GameState, seat: Seat) -> GameState {
        let winner = if self.empty_deck_of(&state, seat) == EmptyDeck::Wins { seat } else { seat.opponent() };
        self.finish_match(state, winner, EndReason::DeckOut, seat, format!("{} ran out of cards in deck!", up(seat)))
    }
}

/// `state` without what was about `card` before it was played. Dart's
/// `_asNewCard`.
pub(super) fn as_new_card(mut state: GameState, card: &Card) -> GameState {
    state.power_modifiers.retain(|m| m.target != card.id);
    state.cost_modifiers.retain(|m| m.target != card.id);
    state.keyword_modifiers.retain(|m| m.target != card.id);
    let id = card.id.text();
    state.remembered.retain(|memory| memory.what != TurnEvent::BattledCharacter || *memory.card_id != *id);
    state
}
