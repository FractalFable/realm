//! The log of a match: Dart's `engine/log.dart` and `match_log_writer.dart`.
//!
//! The engine names what players do. Everything else that changes is found by
//! comparing the match with its mark, so an effect cannot be forgotten.
//!
//! Dart asks whether a list is the very same object as before. Here a list
//! that holds the same counts as the same one. Three things can come out
//! differently because of that, and none did in the matches of `PARITY.md`:
//!
//! - Dart takes a new mark, with the random numbers as they are now, also
//!   when it made new lists that hold the same (a shuffle of two or more
//!   cards that leaves them in the order they had). Here
//!   the old mark stays, so a card that goes to the deck afterwards, before
//!   anything else changes, is not said to be on top or at the bottom.
//! - A card that is in a pile and also shown in a prompt counts as moved in
//!   Dart only if the pile is a new list.
//! - A restriction that ends while one that says the same begins is new in
//!   Dart, which compares its filter as an object, and not new here.

use std::cell::RefCell;
use std::collections::HashMap;

use super::*;

/// The match as it was when the log last caught up with it.
#[derive(Debug)]
pub struct LogMark {
    boards: [Board; 2],
    power_modifiers: Shared<StatModifier>,
    cost_modifiers: Shared<StatModifier>,
    keyword_modifiers: Shared<KeywordModifier>,
    restrictions: Shared<Restriction>,
    prompt: Option<Prompt>,
    /// Another one after a shuffle.
    rng_state: u32,
    /// What did nothing and why, for whoever looks for a mistake.
    notes: Rc<RefCell<Vec<String>>>,
}

impl LogMark {
    fn of(state: &GameState, notes: Rc<RefCell<Vec<String>>>) -> Rc<LogMark> {
        Rc::new(LogMark {
            boards: state.boards.clone(),
            power_modifiers: state.power_modifiers.clone(),
            cost_modifiers: state.cost_modifiers.clone(),
            keyword_modifiers: state.keyword_modifiers.clone(),
            restrictions: state.restrictions.clone(),
            prompt: state.prompt.clone(),
            rng_state: state.rng_state,
            notes,
        })
    }

    fn is_of(&self, state: &GameState) -> bool {
        self.boards == state.boards
            && self.power_modifiers == state.power_modifiers
            && self.cost_modifiers == state.cost_modifiers
            && self.keyword_modifiers == state.keyword_modifiers
            && self.restrictions == state.restrictions
            && self.prompt == state.prompt
    }

    /// Writes down that something did nothing.
    pub fn note(&self, note: String) {
        self.notes.borrow_mut().push(note);
    }
}

/// What the engine writes into the log itself.
pub(super) struct Entry {
    pub actor: Option<Seat>,
    pub kind_of: &'static str,
    /// Empty for none.
    pub kind: &'static str,
    pub message: String,
    pub source: Option<Iid>,
    pub targets: Vec<Iid>,
    pub ability_id: Option<Text>,
    pub hidden: Option<String>,
    pub hidden_for: Option<Seat>,
    pub revealed: Vec<CardId>,
    /// Cards of which the entry says where they went or that they were
    /// rested.
    pub explained: Vec<Iid>,
    /// Whether it is about the Energy, too.
    pub explains_energy: bool,
}

impl Entry {
    pub fn new(actor: impl Into<Option<Seat>>, kind_of: &'static str, kind: &'static str, message: String) -> Entry {
        Entry {
            actor: actor.into(),
            kind_of,
            kind,
            message,
            source: None,
            targets: Vec::new(),
            ability_id: None,
            hidden: None,
            hidden_for: None,
            revealed: Vec::new(),
            explained: Vec::new(),
            explains_energy: false,
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Place {
    Play,
    Hand,
    Deck,
    Life,
    Trash,
    /// In between: a player looks at it, or an effect has taken it out of one
    /// place and not put it into another yet.
    Shown,
}

struct Spot<'a> {
    place: Place,
    owner: Seat,
    card: &'a Card,
}

#[derive(Default)]
struct Line {
    kind_of: &'static str,
    kind: &'static str,
    actor: Option<Seat>,
    message: String,
    hidden: Option<String>,
    hidden_for: Option<Seat>,
    targets: Vec<Iid>,
}

/// A map that keeps the order in which its keys came, as Dart's does.
struct Spots<'a> {
    order: Vec<Iid>,
    of: HashMap<Iid, Spot<'a>>,
}

pub(super) fn up(seat: Seat) -> &'static str {
    match seat {
        Seat::P1 => "P1",
        Seat::P2 => "P2",
    }
}

/// `parts` as they are listed in a sentence.
pub(super) fn join_in_words(parts: &[String]) -> String {
    match parts {
        [] => String::new(),
        [only] => only.clone(),
        [one, two] => format!("{one} and {two}"),
        [first @ .., last] => format!("{}, and {last}", first.join(", ")),
    }
}

fn count_of(count: usize) -> String {
    format!("{count} card{}", if count == 1 { "" } else { "s" })
}

fn signed(value: i64) -> String {
    if value < 0 {
        value.to_string()
    } else {
        format!("+{value}")
    }
}

fn until(duration: ModifierDuration) -> &'static str {
    match duration {
        ModifierDuration::ThisBattle => " during this battle",
        ModifierDuration::ThisTurn => " this turn",
        ModifierDuration::UntilStartOfNextTurn => " until the next turn of its player starts",
        ModifierDuration::UntilEndOfOpponentTurn => " until the opponent's turn ends",
        ModifierDuration::UntilEndOfNextTurn => " until the next turn of its player ends",
        ModifierDuration::Continuous => "",
    }
}

/// What `after` has more than `before`. The key leaves out how long it lasts,
/// which can change without anything new.
fn added<'a, T, K: PartialEq>(before: &[T], after: &'a [T], key_of: impl Fn(&T) -> K) -> Vec<&'a T> {
    let mut left: Vec<K> = before.iter().map(&key_of).collect();
    let mut more = Vec::new();
    for item in after {
        let key = key_of(item);
        match left.iter().position(|known| *known == key) {
            Some(at) => {
                left.swap_remove(at);
            }
            None => more.push(item),
        }
    }
    more
}

impl Engine<'_> {
    /// `state` from which on changes are written down.
    pub(super) fn begin_log(&self, mut state: GameState) -> GameState {
        state.mark = Some(LogMark::of(&state, Rc::default()));
        state
    }

    /// `state` with everything written down, and nothing after it any more.
    pub(super) fn finish_log(&self, state: GameState) -> GameState {
        if state.mark.is_none() {
            return state;
        }
        let mut state = self.catch_up(state, None, None, None, &[], false);
        state.mark = None;
        state
    }

    /// `state` with what `change` makes of it written down.
    pub(super) fn logged(&self, state: GameState, change: impl FnOnce(GameState) -> GameState) -> GameState {
        let state = if self.writes_log { self.begin_log(state) } else { state };
        self.finish_log(change(state))
    }

    /// `state` with the entry that `entry` makes of it, if a log is written.
    pub(super) fn log(&self, state: GameState, entry: impl FnOnce(&GameState) -> Entry) -> GameState {
        if state.mark.is_none() {
            return state;
        }
        let entry = entry(&state);
        self.append_log(state, entry)
    }

    fn append_log(&self, mut state: GameState, entry: Entry) -> GameState {
        let (sequence, turn_number) = (state.sequence, state.turn_number);
        let hidden_for = if entry.hidden.is_some() { entry.hidden_for } else { None };
        state.unseen().log.push(LogEntry {
            sequence,
            turn_number,
            actor: entry.actor,
            kind_of: entry.kind_of.into(),
            message: entry.message,
            kind: (!entry.kind.is_empty()).then(|| entry.kind.into()),
            // None if the card is hidden again (`PendingTrigger::without_card`).
            source: entry.source.filter(|id| *id != Iid::NONE),
            targets: entry.targets,
            ability_id: entry.ability_id,
            hidden: entry.hidden,
            hidden_for,
            revealed_card_ids: entry.revealed.iter().map(|card| self.catalog.card(*card).id.clone()).collect(),
        });
        self.catch_up(state, entry.actor, entry.source, None, &entry.explained, entry.explains_energy)
    }

    /// Writes down that the ability `ability_id` of the card `card` did
    /// nothing.
    pub(super) fn note(&self, state: &GameState, card: CardId, ability_id: &str, why: &str) {
        if let Some(mark) = &state.mark {
            mark.note(format!("{} ({ability_id}) did nothing: {why}", self.catalog.card(card).name_with_id));
        }
    }

    /// `state` with an entry for everything that has changed since its mark.
    pub(super) fn catch_up(
        &self,
        mut state: GameState,
        actor: Option<Seat>,
        source: Option<Iid>,
        ability_id: Option<&Text>,
        explained: &[Iid],
        explains_energy: bool,
    ) -> GameState {
        let Some(mark) = state.mark.clone() else { return state };
        if mark.is_of(&state) && mark.notes.borrow().is_empty() {
            return state;
        }
        let mut lines = Vec::new();
        for seat in SEATS {
            let (before, after) = (&mark.boards[seat.index()], state.board(seat));
            if before != after || mark.prompt != state.prompt {
                self.moves(&mark, &state, seat, explained, &mut lines);
                if !explains_energy {
                    self.energy(before, after, &mut lines);
                }
                self.rested(before, after, explained, &mut lines);
                self.turned_life(before, after, &mut lines);
            }
        }
        self.modifiers(&mark, &state, &mut lines);
        self.new_restrictions(&mark, &state, &mut lines);
        for note in mark.notes.borrow_mut().drain(..) {
            lines.push(Line { kind_of: "abilitySkipped", kind: "ability", hidden: Some(note), ..Line::default() });
        }
        let source = source.filter(|id| self.is_public(&state, *id));
        let (sequence, turn_number) = (state.sequence, state.turn_number);
        state.mark = Some(LogMark::of(&state, mark.notes.clone()));
        if !lines.is_empty() {
            let log = &mut state.unseen().log;
            for line in lines {
                log.push(LogEntry {
                    sequence,
                    turn_number,
                    actor: line.actor.or(actor),
                    kind_of: line.kind_of.into(),
                    message: line.message,
                    kind: Some(line.kind.into()),
                    source,
                    targets: line.targets,
                    ability_id: source.and(ability_id.cloned()),
                    hidden: line.hidden,
                    hidden_for: line.hidden_for,
                    revealed_card_ids: Vec::new(),
                });
            }
        }
        state
    }

    // Cards -------------------------------------------------------------------

    fn moves(&self, mark: &LogMark, state: &GameState, seat: Seat, explained: &[Iid], lines: &mut Vec<Line>) {
        let (old_board, new_board) = (&mark.boards[seat.index()], state.board(seat));
        let before = spots(old_board, new_board, mark.prompt.as_ref());
        let after = spots(new_board, old_board, state.prompt.as_ref());
        let shuffled = mark.rng_state != state.rng_state;
        let mut groups: Vec<((Place, Place, bool, &'static str), Vec<&Card>)> = Vec::new();
        let ids = before.order.iter().chain(after.order.iter().filter(|id| !before.of.contains_key(id)));
        for id in ids {
            let (old, now) = (before.of.get(id), after.of.get(id));
            let from = old.map_or(Place::Shown, |spot| spot.place);
            let to = now.map_or(Place::Shown, |spot| spot.place);
            if from == to || explained.contains(id) {
                continue;
            }
            // The prompt says that a player looks at them.
            if to == Place::Shown && now.is_none() {
                continue;
            }
            let is_public = from == Place::Play
                || to == Place::Play
                || from == Place::Trash
                || to == Place::Trash
                || from == Place::Life && old.is_some_and(|spot| spot.card.face_up)
                || to == Place::Life && now.is_some_and(|spot| spot.card.face_up);
            let deck = &new_board.deck;
            // After a shuffle nobody may learn where the card is.
            let end = if to != Place::Deck || shuffled {
                ""
            } else if deck.first().is_some_and(|card| card.id == *id) {
                "the top of "
            } else if deck.last().is_some_and(|card| card.id == *id) {
                "the bottom of "
            } else {
                ""
            };
            let card = now.or(old).expect("a card that moved").card;
            let key = (from, to, is_public, end);
            match groups.iter_mut().find(|(known, _)| *known == key) {
                Some((_, cards)) => cards.push(card),
                None => groups.push((key, vec![card])),
            }
        }
        let who = up(seat);
        for ((from, to, is_public, end), cards) in groups {
            let text = |what: &str| match (from, to) {
                (Place::Deck, Place::Hand) => format!("{who} drew {what}."),
                (Place::Shown, Place::Play) => format!("{what} went to the board."),
                (_, Place::Shown) => format!("{who} looked at {what}."),
                (_, Place::Play) => format!("{what} went from {} to the board.", self.zone(seat, from)),
                (Place::Shown, _) => format!("{what} went to {end}{}.", self.zone(seat, to)),
                _ => format!("{what} went from {} to {end}{}.", self.zone(seat, from), self.zone(seat, to)),
            };
            let names = self.names(cards.iter().copied());
            let count = count_of(cards.len());
            let owner_sees = from == Place::Hand || to == Place::Hand || from == Place::Shown || to == Place::Shown;
            lines.push(Line {
                kind_of: if from == Place::Deck && to == Place::Hand { "cardsDrawn" } else { "cardsWent" },
                kind: match (from, to) {
                    (Place::Deck, Place::Hand) => "draw",
                    (Place::Life, _) | (_, Place::Life) => "life",
                    (_, Place::Shown) | (Place::Shown, _) => "search",
                    _ => "move",
                },
                actor: Some(seat),
                message: text(if is_public { &names } else { &count }),
                hidden: if is_public { None } else { Some(text(&names)) },
                hidden_for: if !is_public && owner_sees { Some(seat) } else { None },
                targets: if is_public { cards.iter().map(|card| card.id).collect() } else { Vec::new() },
            });
        }
    }

    fn zone(&self, seat: Seat, place: Place) -> String {
        let rules = self.rules();
        format!(
            "{}'s {}",
            up(seat),
            match place {
                Place::Play => "board",
                Place::Hand => "hand",
                Place::Deck => "deck",
                Place::Life => &rules.life_word,
                Place::Trash => &rules.trash_word,
                Place::Shown => "cards",
            }
        )
    }

    fn rested(&self, before: &Board, after: &Board, explained: &[Iid], lines: &mut Vec<Line>) {
        for rested in [true, false] {
            let cards: Vec<&Card> = after
                .in_play()
                .filter(|card| {
                    before.in_play().find(|was| was.id == card.id).is_some_and(|was| was.rested != card.rested)
                        && card.rested == rested
                        && !explained.contains(&card.id)
                })
                .collect();
            if !cards.is_empty() {
                lines.push(Line {
                    kind_of: if rested { "cardsRested" } else { "cardsReadied" },
                    kind: "state",
                    actor: Some(after.seat),
                    message: format!(
                        "{}'s {} became {}.",
                        up(after.seat),
                        self.names(cards.iter().copied()),
                        if rested { "rested" } else { "active" }
                    ),
                    targets: cards.iter().map(|card| card.id).collect(),
                    ..Line::default()
                });
            }
        }
    }

    fn turned_life(&self, before: &Board, after: &Board, lines: &mut Vec<Line>) {
        if before.life == after.life {
            return;
        }
        for face_up in [true, false] {
            let cards: Vec<&Card> = after
                .life
                .iter()
                .filter(|card| before.life.iter().find(|was| was.id == card.id).is_some_and(|was| was.face_up != card.face_up) && card.face_up == face_up)
                .collect();
            if !cards.is_empty() {
                lines.push(Line {
                    kind_of: "lifeTurned",
                    kind: "life",
                    actor: Some(after.seat),
                    message: format!(
                        "{} in {}'s {} was turned face {}.",
                        self.names(cards.iter().copied()),
                        up(after.seat),
                        self.rules().life_word,
                        if face_up { "up" } else { "down" }
                    ),
                    ..Line::default()
                });
            }
        }
    }

    // Energy ------------------------------------------------------------------

    fn energy(&self, before: &Board, after: &Board, lines: &mut Vec<Line>) {
        let was = |id: Iid| before.in_play().find(|card| card.id == id);
        // Energy on a card that has left play is rested now.
        let freed: i64 = before.in_play().filter(|card| after.in_play().all(|now| now.id != card.id)).map(|card| card.attached_energy).sum();
        let active = after.active_energy - before.active_energy;
        let rested = after.rested_energy - before.rested_energy - freed;
        let deck = after.energy_deck - before.energy_deck;
        let attached: Vec<(&Card, i64)> = after
            .in_play()
            .map(|card| (card, card.attached_energy - was(card.id).map_or(0, |was| was.attached_energy)))
            .filter(|(_, more)| *more != 0)
            .collect();
        let word = &self.rules().energy_word;
        let who = up(after.seat);
        let line = |kind_of: &'static str, message: String, targets: Vec<Iid>| Line { kind_of, kind: "energy", actor: Some(after.seat), message, targets, ..Line::default() };
        if attached.is_empty() {
            match (active, rested, deck) {
                (0, 0, 0) => {}
                (a, 0, d) if d < 0 && a == -d => lines.push(line("energyGained", format!("{who} gained {a} {word}."), Vec::new())),
                (0, r, d) if d < 0 && r == -d => lines.push(line("energyGained", format!("{who} gained {r} rested {word}."), Vec::new())),
                (_, _, d) if d > 0 => lines.push(line("energyReturned", format!("{who} returned {d} {word}."), Vec::new())),
                (a, _, 0) if a < 0 => lines.push(line("energyRested", format!("{who} rested {} {word}.", -a), Vec::new())),
                (a, _, 0) if a > 0 => lines.push(line("energyReadied", format!("{who} set {a} {word} active."), Vec::new())),
                _ => lines.push(line("energyChanged", self.energy_now(after), Vec::new())),
            }
            return;
        }
        if deck == 0 && active > 0 && attached.iter().all(|(_, more)| *more < 0) {
            lines.push(line("energyReadied", format!("{who} set {active} {word} active."), Vec::new()));
            return;
        }
        for (card, more) in attached {
            let name = &self.catalog.card(card.card).name_with_id;
            lines.push(line(
                if more > 0 { "energyAttached" } else { "energyTaken" },
                if more > 0 { format!("{more} {word} went to {who}'s {name}.") } else { format!("{} {word} left {who}'s {name}.", -more) },
                vec![card.id],
            ));
        }
        if deck > 0 {
            lines.push(line("energyReturned", format!("{who} returned {deck} {word}."), Vec::new()));
        } else if deck < 0 {
            lines.push(line("energyChanged", self.energy_now(after), Vec::new()));
        }
    }

    fn energy_now(&self, board: &Board) -> String {
        format!(
            "{}'s {} is now {} active, {} rested, and {} in its deck.",
            up(board.seat),
            self.rules().energy_word,
            board.active_energy,
            board.rested_energy,
            board.energy_deck
        )
    }

    // Modifiers ---------------------------------------------------------------

    fn about(&self, state: &GameState, id: Iid, by: Seat, text: impl Fn(&str) -> String) -> Option<Line> {
        let spot = find(state, id)?;
        let is_public = self.is_public(state, id);
        let name = &self.catalog.card(spot.card.card).name_with_id;
        Some(Line {
            kind_of: "cardChanged",
            kind: "state",
            actor: Some(by),
            message: text(if is_public { name } else { "A card" }),
            hidden: if is_public { None } else { Some(text(name)) },
            hidden_for: if is_public { None } else { Some(spot.owner) },
            targets: if is_public { vec![id] } else { Vec::new() },
        })
    }

    fn modifiers(&self, mark: &LogMark, state: &GameState, lines: &mut Vec<Line>) {
        let rules = self.rules();
        for m in added(&mark.power_modifiers, &state.power_modifiers, |m| (m.target, m.delta, m.is_base, m.source_seat)) {
            lines.extend(self.about(state, m.target, m.source_seat, |name| {
                let spot = find(state, m.target).expect("the card");
                let now = if spot.place == Place::Play { format!(" (now {})", state.effective_power(spot.owner, spot.card, self.catalog)) } else { String::new() };
                if m.is_base {
                    format!("{name} got a base power of {}{}{now}.", m.delta, until(m.duration))
                } else {
                    format!("{name} got {} power{}{now}.", signed(m.delta), until(m.duration))
                }
            }));
        }
        for m in added(&mark.cost_modifiers, &state.cost_modifiers, |m| (m.target, m.delta, m.is_base, m.source_seat)) {
            lines.extend(self.about(state, m.target, m.source_seat, |name| format!("{name} got {} cost{}.", signed(m.delta), until(m.duration))));
        }
        for m in added(&mark.keyword_modifiers, &state.keyword_modifiers, |m| (m.target, m.keyword, m.source_seat)) {
            lines.extend(self.about(state, m.target, m.source_seat, |name| match (m.keyword, m.count) {
                (CardKeyword::CheaperNextPlay, Some(count)) => {
                    format!("The next play that fits costs {count} {} less because of {name}{}.", rules.energy_word, until(m.duration))
                }
                (CardKeyword::EnergyStaysRested, Some(count)) => {
                    format!("{count} rested {} beside {name} will not become active in the next refresh.", rules.energy_word)
                }
                (CardKeyword::PaysToAttack, Some(count)) => {
                    format!("{name} can only attack if its player trashes {count} cards{}.", until(m.duration))
                }
                _ => format!(
                    "{name} got [{}]{}{}.",
                    rules.keyword_word(m.keyword),
                    if m.against.is_none() { "" } else { " against some cards" },
                    until(m.duration)
                ),
            }));
        }
    }

    fn new_restrictions(&self, mark: &LogMark, state: &GameState, lines: &mut Vec<Line>) {
        let rules = self.rules();
        for r in added(&mark.restrictions, &state.restrictions, |r| (r.what, r.filter.clone(), r.source_seat)) {
            let whose = match r.filter.as_ref().map(|filter| filter.owner) {
                None | Some(TargetOwner::Me) => Some(up(r.source_seat)),
                Some(TargetOwner::Opponent) => Some(up(r.source_seat.opponent())),
                Some(TargetOwner::Any) => None,
            };
            let cards = whose.map_or("Some cards".to_string(), |whose| format!("Some of {whose}'s cards"));
            let whose = whose.unwrap_or("null");
            let lasts = until(r.duration);
            lines.push(Line {
                kind_of: "restricted",
                kind: "state",
                actor: Some(r.source_seat),
                message: match r.what {
                    Forbidden::Play => format!("{cards} cannot be played{}{lasts}.", if r.from_hand { " from hand" } else { "" }),
                    Forbidden::Block => format!("{cards} cannot block{lasts}."),
                    Forbidden::Draw => format!("Effects of {whose}'s cards cannot draw{lasts}."),
                    Forbidden::LifeToHand => format!("Effects of {whose}'s cards cannot take {} into hand{lasts}.", rules.life_word),
                    Forbidden::SetEnergyActive => format!("Effects of {whose}'s cards cannot set {} active{lasts}.", rules.energy_word),
                },
                ..Line::default()
            });
        }
    }

    // Words -------------------------------------------------------------------

    fn names<'c>(&self, cards: impl Iterator<Item = &'c Card>) -> String {
        join_in_words(&cards.map(|card| self.catalog.card(card.card).name_with_id.clone()).collect::<Vec<_>>())
    }

    pub(super) fn name_of(&self, to: CardDestination) -> &str {
        use CardDestination::*;
        match to {
            Hand => "hand",
            Trash => &self.rules().trash_word,
            DeckTop | DeckBottom | DeckTopOrBottom | DeckShuffled => "deck",
            LifeTop | LifeBottom | LifeTopOrBottom => &self.rules().life_word,
        }
    }

    /// The names of `cards` in a sentence, or nothing where no log is
    /// written.
    pub(super) fn names_of(&self, cards: &[Card]) -> String {
        if self.writes_log {
            self.names(cards.iter())
        } else {
            String::new()
        }
    }

    /// The card `id` in play with its power, for a sentence.
    pub(super) fn with_power(&self, state: &GameState, id: Iid) -> String {
        match state.find_in_play(id) {
            Some((seat, card)) => {
                let def = self.catalog.card(card.card);
                format!("{} ({}, {})", def.name, def.printed_id, state.effective_power(seat, card, self.catalog))
            }
            None => "a card".to_string(),
        }
    }

    /// The end of a sentence that says which power the card `id` has now.
    pub(super) fn power_now(&self, state: &GameState, id: Iid) -> String {
        match state.find_in_play(id) {
            Some((seat, card)) => {
                format!(". {} now has {} power", self.catalog.card(card.card).name_with_id, state.effective_power(seat, card, self.catalog))
            }
            None => String::new(),
        }
    }

    pub(super) fn ability_name_of(&self, trigger: AbilityTrigger) -> String {
        let rules = self.rules();
        match trigger {
            AbilityTrigger::OnPlay => "[On Play]".into(),
            AbilityTrigger::WhenAttacking => "[When Attacking]".into(),
            AbilityTrigger::OnBlock => "[On Block]".into(),
            AbilityTrigger::OnKo => format!("[On {}]", rules.knocked_out_word),
            AbilityTrigger::ActivateMain => "[Activate: Main]".into(),
            AbilityTrigger::Counter => format!("[{}]", rules.counter_word),
            AbilityTrigger::LifeTrigger => format!("[{}]", rules.trigger_word),
            AbilityTrigger::EndOfTurn => "[End of Turn]".into(),
            AbilityTrigger::YourTurnAura => "[Start of Turn]".into(),
            AbilityTrigger::OnOpponentAttack => "[On Opponent's Attack]".into(),
            AbilityTrigger::OnAttacked => "[When Attacked]".into(),
            AbilityTrigger::EndOfOpponentTurn => "[End of Opponent's Turn]".into(),
            AbilityTrigger::OnGameStart => "[Start of Game]".into(),
            _ => "An ability".into(),
        }
    }

    /// Writes down that a player did not use the ability of `trigger`.
    pub(super) fn declined(&self, state: GameState, trigger: &PendingTrigger) -> GameState {
        self.log(state, |state| {
            let name = &self.catalog.card(trigger.source_card).name_with_id;
            let is_public = state.find_in_play(trigger.source).is_some();
            let text = format!("{} did not use {} of {name}.", up(trigger.controller), self.ability_name_of(trigger.trigger));
            Entry {
                source: if is_public { Some(trigger.source) } else { None },
                hidden: if is_public { None } else { Some(text.clone()) },
                hidden_for: Some(trigger.controller),
                ..Entry::new(trigger.controller, "abilityDeclined", "ability", if is_public { text } else { String::new() })
            }
        })
    }

    /// Whether both players see the card `id` where it is.
    fn is_public(&self, state: &GameState, id: Iid) -> bool {
        match find(state, id) {
            Some(Spot { place: Place::Play | Place::Trash, .. }) => true,
            Some(Spot { place: Place::Life, card, .. }) => card.face_up,
            _ => false,
        }
    }
}

fn find(state: &GameState, id: Iid) -> Option<Spot<'_>> {
    for seat in SEATS {
        let board = state.board(seat);
        let spot = |place, card| Some(Spot { place, owner: seat, card });
        if let Some(card) = board.in_play().find(|card| card.id == id) {
            return spot(Place::Play, card);
        }
        for (place, cards) in [(Place::Hand, &board.hand), (Place::Trash, &board.trash), (Place::Life, &board.life), (Place::Deck, &board.deck)] {
            if let Some(card) = cards.iter().find(|card| card.id == id) {
                return spot(place, card);
            }
        }
    }
    None
}

/// The cards of `board` that are not where `other` has them, or that can be
/// somewhere else in it.
fn spots<'a>(board: &'a Board, other: &Board, prompt: Option<&'a Prompt>) -> Spots<'a> {
    let seat = board.seat;
    let mut found = Spots { order: Vec::new(), of: HashMap::new() };
    let mut put = |place: Place, card: &'a Card| {
        if found.of.insert(card.id, Spot { place, owner: seat, card }).is_none() {
            found.order.push(card.id);
        }
    };
    let lists: [(Place, &'a Shared<Card>, &Shared<Card>); 5] = [
        (Place::Play, &board.characters, &other.characters),
        (Place::Hand, &board.hand, &other.hand),
        (Place::Deck, &board.deck, &other.deck),
        (Place::Life, &board.life, &other.life),
        (Place::Trash, &board.trash, &other.trash),
    ];
    for (at, (place, cards, others)) in lists.into_iter().enumerate() {
        if cards != others {
            cards.iter().for_each(|card| put(place, card));
        }
        if at == 0 {
            board.stage.iter().for_each(|card| put(Place::Play, card));
        }
    }
    match prompt {
        // Those of the trash are still there, where everybody sees them.
        Some(Prompt::SelectFromRevealed { player, revealed, .. }) if *player == seat => {
            revealed.iter().filter(|card| board.trash.iter().all(|trashed| trashed.id != card.id)).for_each(|card| put(Place::Shown, card));
        }
        Some(Prompt::LifeTrigger { player, life_card, .. }) if *player == seat => put(Place::Shown, life_card),
        _ => {}
    }
    found
}
