//! `GameEngine` of `game_engine.dart`: the start of a match, and what a move
//! does to it. The parts by topic are in `engine/`, as in Dart.

use std::rc::Rc;

use crate::ability::*;
use crate::action::Action;
use crate::cards::*;
use crate::catalog::{CardId, Catalog};
use crate::deck::{validate_deck, validate_free_deck};
use crate::filter::*;
use crate::ids::{Iid, Seat};
use crate::json::*;
use crate::rng::Rng;
use crate::rules::*;
use crate::state::*;
use crate::steps::*;

mod battle;
mod costs;
mod effects;
mod energy;
mod life;
mod log;
mod main_phase;
mod prompts;
mod targets;
mod triggers;
mod turn;
mod zones;

use effects::draw;
pub use log::LogMark;
use log::{up, Entry};
use life::{face_down, from_own_life, turnable};
use prompts::arrangements;
use targets::{starts_to_move, target_combinations};
use turn::without_modifiers;
use zones::{as_new_card, put, put_all, take};

const SEATS: [Seat; 2] = [Seat::P1, Seat::P2];

/// Something that abilities can react to. Dart's `_Happening`.
struct Happening<'a> {
    /// The match as it was when that happened.
    seen: &'a GameState,
    cards: Vec<Iid>,
    effect_of: Option<Seat>,
    character_of: Option<Seat>,
    in_battle: bool,
    is_ko: bool,
    whose: Option<Seat>,
    to_hand_of: Option<Seat>,
    from: Option<TargetZone>,
    is_in_hand: bool,
    count: i64,
}

impl<'a> Happening<'a> {
    fn new(seen: &'a GameState, cards: Vec<Iid>) -> Happening<'a> {
        Happening { seen, cards, effect_of: None, character_of: None, in_battle: false, is_ko: false, whose: None, to_hand_of: None, from: None, is_in_hand: false, count: 1 }
    }
}

fn enqueue(mut state: GameState, triggers: Vec<PendingTrigger>) -> GameState {
    state.unseen().pending_triggers.extend(triggers);
    state
}

/// `ids` without those that come again, as a set of Dart keeps them.
fn unique(ids: impl Iterator<Item = Iid>) -> Vec<Iid> {
    let mut all = Vec::new();
    for id in ids {
        if !all.contains(&id) {
            all.push(id);
        }
    }
    all
}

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

impl RuleErrorCode {
    /// The name in Dart.
    pub fn name(self) -> String {
        let name = format!("{self:?}");
        name[..1].to_lowercase() + &name[1..]
    }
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

    /// Starts a match as Dart's `createMatch` does: only with decks that may
    /// be played, under the rules of the game or, with `free_decks`, with any
    /// cards together.
    pub fn start_match(&self, match_id: &str, decks: [&DeckList; 2], seed: i64, terms: [SeatTerms; 2], free_decks: bool) -> EngineResult {
        if let Some(why) = self.refused_deck(decks, free_decks) {
            return refuse(RuleErrorCode::InvalidDeck, why);
        }
        self.create_match(match_id, decks, seed, terms)
    }

    /// Why a match with `decks` does not start, if one of them may not be
    /// played.
    pub fn refused_deck(&self, decks: [&DeckList; 2], free_decks: bool) -> Option<String> {
        decks.iter().zip(["P1", "P2"]).find_map(|(deck, seat)| {
            let issues = if free_decks { validate_free_deck(deck, self.catalog) } else { validate_deck(deck, self.catalog) };
            issues.first().map(|issue| format!("{seat} deck invalid: {}", issue.message))
        })
    }

    /// A shuffled match that waits for who goes first, without looking at the
    /// decks: they have to be known
    /// to the catalog, with a Leader. [`Engine::start_match`] checks them.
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
                characters: Vec::new().into(),
                stage: None,
                active_energy: terms.extra_energy,
                rested_energy: 0,
                energy_deck: self.catalog.energy_of(leader) + terms.more_energy - terms.extra_energy,
                deck: deck.into(),
                hand: cards.into(),
                life: Vec::new().into(),
                trash: Vec::new().into(),
            }
        };
        let boards = [board(Seat::P1), board(Seat::P2)];
        let state = GameState::new(Match {
            match_id: match_id.into(),
            turn_number: 0,
            first_player: decider,
            active_player: decider,
            phase: TurnPhase::ChooseTurnOrder,
            turn_point: None,
            boards,
            battle: None,
            power_modifiers: Shared::default(),
            cost_modifiers: Shared::default(),
            keyword_modifiers: Shared::default(),
            restrictions: Shared::default(),
            prompt: Some(Prompt::ChooseTurnOrder { player: decider }),
            pending_triggers: Shared::default(),
            pending_removals: Shared::default(),
            at_end_of_turn: Shared::default(),
            at_opponents_main: Shared::default(),
            turn_ending: false,
            next_turn_of: None,
            hands_trashed: Shared::default(),
            remembered: Shared::default(),
            moved: 0,
            ability_steps: 0,
            rng_state: rng.state,
            sequence: 0,
            winner: None,
            end_reason: None,
            log: Shared::from(vec![LogEntry {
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
            }]),
        });
        if !rules.chooses_turn_order {
            let mut next = state;
            next.unseen().sequence -= 1;
            return Ok(self.logged(next, |next| self.advance(self.start_with(next, decider))));
        }
        Ok(state)
    }

    fn rules(&self) -> &GameRules {
        &self.catalog.rules
    }

    fn finish_match(&self, mut state: GameState, winner: Seat, reason: EndReason, actor: Seat, message: String) -> GameState {
        state.unseen().phase = TurnPhase::GameOver;
        state.battle = None;
        state.unseen().prompt = None;
        state.unseen().pending_triggers.clear();
        state.unseen().pending_removals.clear();
        state.unseen().winner = Some(winner);
        state.unseen().end_reason = Some(reason);
        self.log(state, |_| Entry::new(actor, "matchEnded", "matchLifecycle", message))
    }

    /// What `action` of `actor` makes of `state`, or why it is refused.
    pub fn apply_action(&self, state: &GameState, actor: Seat, action: &Action) -> EngineResult {
        if !self.writes_log {
            return self.apply(state, actor, action).map(|next| self.advance(next));
        }
        let marked = self.begin_log(state.clone());
        self.apply(&marked, actor, action).map(|next| self.finish_log(self.advance(next)))
    }

    fn apply(&self, state: &GameState, actor: Seat, action: &Action) -> EngineResult {
        use RuleErrorCode::*;
        if state.is_game_over() {
            return refuse(MatchAlreadyOver, "Match is already over.");
        }
        if matches!(action, Action::Concede) {
            let mut next = state.clone();
            next.unseen().sequence += 1;
            return Ok(self.finish_match(next, actor.opponent(), EndReason::Concede, actor, format!("{} conceded.", up(actor))));
        }
        if state.prompt.is_some() {
            return self.apply_prompt_action(state, actor, action);
        }
        if state.battle.is_some() {
            return self.apply_battle_action(state, actor, action);
        }
        if state.phase != TurnPhase::Main {
            return refuse(WrongPhase, format!("Actions are not permitted during phase {}.", state.phase.name()));
        }
        if actor != state.active_player {
            return refuse(NotYourTurn, "It is not your turn.");
        }
        let phase = self.phase_of(state).0;
        let kind = match action {
            Action::AttachEnergy { .. } => Some(RulesAction::Attach),
            Action::PlayCard { .. } => Some(RulesAction::Play),
            Action::ActivateAbility { .. } => Some(RulesAction::Activate),
            Action::DeclareAttack { .. } => Some(RulesAction::Attack),
            _ => None,
        };
        if kind.is_some_and(|kind| !phase.actions.contains(&kind)) {
            return refuse(WrongPhase, format!("That cannot be done in the phase {}.", phase.name));
        }
        match action {
            Action::AttachEnergy { target, amount } => self.apply_attach_energy(state, actor, *target, *amount),
            Action::PlayCard { hand, trash_character } => self.apply_play_card(state, actor, *hand, *trash_character),
            Action::ActivateAbility { source, ability_id } => self.apply_activate_ability(state, actor, *source, ability_id),
            Action::DeclareAttack { attacker, target } => self.apply_declare_attack(state, actor, *attacker, *target),
            Action::EndMainPhase => {
                let mut next = state.clone();
                next.unseen().sequence += 1;
                Ok(self.leave_phase(next))
            }
            _ => refuse(WrongPhase, "That action cannot be taken during Main Phase."),
        }
    }

    /// What `actor` can do now, in the order in which Dart lists it.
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
                Prompt::ConfirmAbility { trigger, others } => {
                    let mut actions = Vec::new();
                    if others.is_empty() {
                        actions.push(Action::ConfirmAbility { use_it: true, index: None, all: false });
                    } else {
                        actions.extend((0..=others.len() as i64).map(|i| Action::ConfirmAbility { use_it: true, index: Some(i), all: false }));
                    }
                    if others.is_empty() || trigger.optional {
                        actions.push(Action::ConfirmAbility { use_it: false, index: None, all: false });
                    }
                    actions
                }
                Prompt::ChooseOption { labels, .. } => (0..labels.len() as i64).map(|index| Action::ChooseOption { index }).collect(),
                Prompt::ArrangeCards { cards, to_bottom, .. } => arrangements(cards, *to_bottom),
                Prompt::SelectFromRevealed { eligible, .. } => {
                    eligible.iter().map(|id| Action::SelectRevealed { chosen: Some(*id) }).chain([Action::SelectRevealed { chosen: None }]).collect()
                }
                Prompt::SelectTargets { candidates, min_targets, max_targets, .. } => {
                    let mut actions = Vec::new();
                    if *min_targets == 0 {
                        actions.push(Action::SelectTargets { targets: Vec::new() });
                    }
                    if *min_targets <= 1 && *max_targets >= 1 {
                        actions.extend(candidates.iter().map(|id| Action::SelectTargets { targets: vec![*id] }));
                    }
                    if *min_targets > 1 && candidates.len() as i64 >= *min_targets {
                        actions.extend(target_combinations(candidates, *min_targets as usize, 12).into_iter().map(|targets| Action::SelectTargets { targets }));
                    }
                    actions
                }
            };
        }
        if let Some(battle) = &state.battle {
            if battle.defender_seat != actor {
                return Vec::new();
            }
            let board = state.board(actor);
            return match battle.step {
                BattleStep::Block => {
                    self.eligible_blockers(state, battle).into_iter().map(|id| Action::DeclareBlocker { blocker: Some(id) }).chain([Action::DeclareBlocker { blocker: None }]).collect()
                }
                BattleStep::Counter => {
                    let mut actions = Vec::new();
                    for card in &board.hand {
                        let def = self.catalog.card(card.card);
                        if state.counter_of(card, self.catalog) > 0
                            || def.ctype == CardType::Event
                                && def.has_ability_for(AbilityTrigger::Counter)
                                && board.active_energy >= state.effective_cost(card, self.catalog)
                        {
                            actions.push(Action::PlayCounter { hand: card.id });
                        }
                    }
                    actions.push(Action::PassCounter);
                    actions
                }
                _ => Vec::new(),
            };
        }
        if state.phase != TurnPhase::Main || state.active_player != actor {
            return Vec::new();
        }
        let rules = self.rules();
        let board = state.board(actor);
        let opponent = state.board(actor.opponent());
        let allowed = &self.phase_of(state).0.actions;
        let mut actions = Vec::new();
        if allowed.contains(&RulesAction::Play) {
            for card in &board.hand {
                let def = self.catalog.card(card.card);
                if board.active_energy < state.play_cost(actor, card, self.catalog) || !state.may_play(actor, card, self.catalog, true) {
                    continue;
                }
                let play = |trash_character| Action::PlayCard { hand: card.id, trash_character };
                match def.ctype {
                    CardType::Event => {
                        if def.has_ability_for(AbilityTrigger::OnPlay) {
                            actions.push(play(None));
                        }
                    }
                    CardType::Stage => actions.push(play(None)),
                    CardType::Character => {
                        if (board.characters.len() as i64) < rules.max_characters {
                            actions.push(play(None));
                        } else if rules.full_board == FullBoard::Replace {
                            actions.extend(board.characters.iter().map(|existing| play(Some(existing.id))));
                        }
                    }
                    CardType::Leader => {}
                }
            }
        }
        if allowed.contains(&RulesAction::Attach) && board.active_energy > 0 {
            actions.extend(std::iter::once(&board.leader).chain(&board.characters).map(|card| Action::AttachEnergy { target: card.id, amount: 1 }));
        }
        if allowed.contains(&RulesAction::Activate) {
            for card in state.cards_in_play(actor) {
                for ability in self.catalog.card(card.card).abilities_for(AbilityTrigger::ActivateMain) {
                    if self.can_activate_ability(state, actor, card, ability).is_none() {
                        actions.push(Action::ActivateAbility { source: card.id, ability_id: ability.id.to_string() });
                    }
                }
            }
        }
        if allowed.contains(&RulesAction::Attack) {
            for card in std::iter::once(&board.leader).chain(&board.characters) {
                if !state.can_attack(card, self.catalog) {
                    continue;
                }
                for target in std::iter::once(&opponent.leader).chain(&opponent.characters) {
                    if state.can_be_attacked(target, self.catalog, card) {
                        actions.push(Action::DeclareAttack { attacker: card.id, target: target.id });
                    }
                }
            }
        }
        actions.push(Action::EndMainPhase);
        actions
    }
}
