//! `GameEngine` of `game_engine.dart`: the start of a match, and what a move
//! does to it. The parts by topic are in `engine/`, as in Dart.

use crate::action::Action;
use crate::catalog::Catalog;
use crate::ids::{Iid, Seat};
use crate::json::*;
use crate::rng::Rng;
use crate::state::*;

/// Why a move is refused. Dart's `RuleErrorCode`.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum RuleErrorCode {
    InvalidDeck,
    MatchAlreadyOver,
    NotYourTurn,
    WrongPhase,
    PromptRequired,
    InvalidPromptResponse,
    CardNotFound,
    InsufficientEnergy,
    BoardFull,
    CannotAttackNow,
    InvalidAttackTarget,
    InvalidBlocker,
    InvalidCounter,
    AbilityUnavailable,
    InvalidTarget,
}

#[derive(Clone, PartialEq, Debug)]
pub struct RuleError {
    pub code: RuleErrorCode,
    pub message: String,
}

pub type EngineResult = Result<GameState, RuleError>;

pub fn refuse<T>(code: RuleErrorCode, message: impl Into<String>) -> Result<T, RuleError> {
    Err(RuleError { code, message: message.into() })
}

/// A deck as `DeckList.toJson` writes it.
#[derive(Clone, Debug)]
pub struct DeckList {
    pub leader_id: String,
    pub main_deck: Vec<(String, i64)>,
}

impl DeckList {
    pub fn from_json(json: &Obj) -> DeckList {
        DeckList {
            leader_id: req_str(json, "leaderId").trim().to_uppercase(),
            main_deck: opt_list(json, "mainDeck")
                .iter()
                .map(|entry| (req_str(obj(entry), "cardId").trim().to_uppercase(), req_int(obj(entry), "count")))
                .collect(),
        }
    }

    pub fn main_deck_count(&self) -> i64 {
        self.main_deck.iter().map(|(_, count)| count).sum()
    }
}

/// A head start of one player. Dart's `SeatTerms`.
#[derive(Clone, Copy, Default, Debug)]
pub struct SeatTerms {
    pub extra_cards: i64,
    pub extra_energy: i64,
    pub more_energy: i64,
}

pub struct Engine<'a> {
    pub catalog: &'a Catalog,
    /// Whether the log of a match grows.
    pub writes_log: bool,
}

impl<'a> Engine<'a> {
    pub fn new(catalog: &'a Catalog, writes_log: bool) -> Engine<'a> {
        Engine { catalog, writes_log }
    }

    /// A shuffled match that waits for who goes first. Dart checks the decks
    /// before, which this leaves to it.
    pub fn create_match(&self, match_id: &str, decks: [&DeckList; 2], seed: i64, terms: [SeatTerms; 2]) -> EngineResult {
        let rules = &self.catalog.rules;
        for (deck, seat) in decks.iter().zip(terms) {
            let leader = self.catalog.require(&deck.leader_id);
            let dealt = seat.extra_cards + rules.dealt(leader.life.expect("a leader has life"));
            if seat.extra_cards < 0
                || seat.extra_energy < 0
                || seat.more_energy < 0
                || seat.extra_energy > self.catalog.energy_of(leader) + seat.more_energy
                || dealt >= deck.main_deck_count()
            {
                return refuse(RuleErrorCode::InvalidDeck, "The head start does not fit the deck.");
            }
        }

        let mut rng = Rng::new(seed);
        let decider = if rng.next_int(2) == 0 { Seat::P1 } else { Seat::P2 };
        let mut board = |seat: Seat| {
            let (deck, terms) = (decks[seat.index()], terms[seat.index()]);
            let leader = self.catalog.require(&deck.leader_id);
            let mut ids = Vec::new();
            for (card_id, count) in &deck.main_deck {
                let card = self.catalog.require(card_id).index;
                ids.extend((0..*count).map(|_| card));
            }
            rng.shuffle(&mut ids);
            // Numbered after the shuffle, so that a number tells nothing.
            let mut cards: Vec<Card> = ids.iter().enumerate().map(|(i, card)| Card::new(Iid::of_deck(seat, i), *card)).collect();
            let deck = cards.split_off(terms.extra_cards as usize);
            Board {
                seat,
                leader: Card::new(Iid::leader(seat), leader.index),
                characters: Vec::new(),
                stage: None,
                active_energy: terms.extra_energy,
                rested_energy: 0,
                energy_deck: self.catalog.energy_of(leader) + terms.more_energy - terms.extra_energy,
                deck,
                hand: cards,
                life: Vec::new(),
                trash: Vec::new(),
            }
        };
        let boards = [board(Seat::P1), board(Seat::P2)];
        let state = GameState {
            match_id: match_id.into(),
            turn_number: 0,
            first_player: decider,
            active_player: decider,
            phase: TurnPhase::ChooseTurnOrder,
            turn_point: None,
            boards,
            battle: None,
            power_modifiers: Vec::new(),
            cost_modifiers: Vec::new(),
            keyword_modifiers: Vec::new(),
            restrictions: Vec::new(),
            prompt: Some(Prompt::ChooseTurnOrder { player: decider }),
            pending_triggers: Vec::new(),
            pending_removals: Vec::new(),
            at_end_of_turn: Vec::new(),
            at_opponents_main: Vec::new(),
            turn_ending: false,
            next_turn_of: None,
            hands_trashed: Vec::new(),
            remembered: Vec::new(),
            moved: 0,
            ability_steps: 0,
            rng_state: rng.state,
            sequence: 0,
            winner: None,
            end_reason: None,
            log: vec![LogEntry {
                sequence: 0,
                turn_number: 0,
                actor: Some(decider),
                kind_of: "matchStarted".into(),
                message: format!("{} won the roll and may choose who goes first.", decider.name().to_uppercase()),
                kind: Some("matchLifecycle".into()),
                source: None,
                targets: Vec::new(),
                ability_id: None,
                hidden: None,
                hidden_for: None,
                revealed_card_ids: Vec::new(),
            }],
        };
        if !rules.chooses_turn_order {
            unimplemented!("a game without a choice of who goes first");
        }
        Ok(state)
    }

    pub fn apply_action(&self, _state: &GameState, _actor: Seat, action: &Action) -> EngineResult {
        unimplemented!("action {}", action.to_json()["kind"])
    }

    pub fn legal_actions(&self, state: &GameState, actor: Seat) -> Vec<Action> {
        if state.is_game_over() {
            return Vec::new();
        }
        if let Some(prompt) = &state.prompt {
            if prompt.player() != actor {
                return Vec::new();
            }
            return match prompt {
                Prompt::ChooseTurnOrder { .. } => vec![Action::ChooseTurnOrder { go_first: true }, Action::ChooseTurnOrder { go_first: false }],
                Prompt::Mulligan { .. } => vec![Action::Mulligan { keep_hand: true }, Action::Mulligan { keep_hand: false }],
                Prompt::LifeTrigger { .. } => vec![Action::ResolveLifeTrigger { activate: true }, Action::ResolveLifeTrigger { activate: false }],
                _ => unimplemented!("legal actions of this prompt"),
            };
        }
        unimplemented!("legal actions without a prompt")
    }
}
