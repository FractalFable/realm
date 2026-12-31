//! What the bot's network reads of a match: `NetworkInput`, `NetworkLayout`
//! and the lists of inputs of `bot_network.dart`, `PositionFeature` of
//! `planning_bot.dart`, and the moves that a free network chooses from
//! (`PlanningBot.freeMoves` and `distinctMoves`).
//!
//! The lists of inputs are in one place each, with `COUNT` behind them, so
//! that a new input in Dart is one more name here and one more line where the
//! state is read.

use std::collections::HashSet;

use crate::action::Action;
use crate::cards::{CardKeyword, CardType};
use crate::catalog::{CardId, Catalog};
use crate::filter::{AbilityTrigger, TargetOwner};
use crate::ids::{Iid, Seat};
use crate::rng::Rng;
use crate::state::{Board, Card, GameState, Prompt};
use crate::steps::Step;

/// Makes a list of inputs with the places that Dart's `index` gives them.
macro_rules! inputs {
    ($name:ident { $($item:ident),+ $(,)? }) => {
        #[derive(Clone, Copy, PartialEq, Eq, Debug)]
        #[repr(usize)]
        pub enum $name { $($item),+ }
        impl $name {
            pub const ALL: &'static [$name] = &[$($name::$item),+];
            pub const COUNT: usize = Self::ALL.len();
        }
    };
}

inputs!(CardZone {
    Leader, Hand, Play, Rested, Stage, Trash, TheirLeader, TheirHand, TheirPlay, TheirRested, TheirStage, TheirTrash, Asking, Attacking,
    Attacked, Waiting, TheirShown,
});

inputs!(CardRole {
    Play, Activate, AttackWith, AttackLeaderWith, Attack, Attach, Block, Counter, ChooseOwn, ChooseTheirs, Take, Use, Refuse, Top, Bottom,
    Option2, Option3, Option4, Gets,
});

inputs!(SituationFeature {
    Always, OwnTurn, GoesFirst, Turn, ActiveEnergy, TheirActiveEnergy, TheirHand, ReadyAttackers, AttachedEnergy, InBattle, Defending,
    LeaderIsAttacked, Lead, ChoosesTargets, ChoosesCard, Confirms, FirstHand, LifeTrigger, RestedEnergy, EnergyDeck, TheirEnergyDeck,
    LeaderAbility, Abilities, TheirShown, TheirShownCounter, ComingBehind, Coming0, Coming1, Coming2, Coming3, Coming4, Coming5,
});

inputs!(MoveFeature {
    Usual, GoFirst, GoSecond, KeepHand, NewHand, Attach, AttachToLeader, AttachToRested, PlayCharacter, PlayEvent, PlayStage,
    ReplaceCharacter, PlayCost, EnergyLeft, Activate, AttackLeader, AttackCharacter, AttackerIsLeader, NoBlock, Block, CounterCard,
    CounterEvent, CounterAmount, PassCounter, UseTrigger, LeaveTrigger, ChooseOwn, ChooseTheirs, ChooseNothing, Take, TakeNothing, Use,
    Refuse, Option1, Option2, Option3, Option4, EndTurn, EndTurnWithEnergy, EndTurnWithAttackers, LeaderBehind, Leader0, Leader1, Leader2,
    Leader3, Leader4, Leader5, CharacterBehind, Character0, Character1, Character2, Character3, Character4, Character5, AttachedBehind,
    Attached0, Attached1, Attached2, Attached3, Attached4, Attached5, DefenseHolds, Defense0, Defense1, Defense2, Defense3, Defense4,
    Defense5, ChosenFights, ChosenIdle, ChosenPower, ChosenRested, ChosenTheirPower, EventAmount, EventStops, ActivateLeader,
    ActivateWithEnergyDeck, ReturnActive, ReturnRested, Option5, HowMany,
});

inputs!(PositionFeature {
    Life1, Life2, Life3, Life4, Life5, Hand, HandAboveSix, Counter, Playable, PlayableCost, Characters, StrongCharacters, DearCharacters,
    Cost, Power, Blockers, Keywords, Rested, LeaderPower, Energy, Stage, Trash, Attackers, Hits, Pressure, Danger, LifeTimesHand,
    LifeTimesEnergy, PowerTimesEnergy, DeckOut,
});

impl PositionFeature {
    /// About how big each one gets, to bring all to the same size.
    fn size(self) -> f64 {
        use PositionFeature::*;
        match self {
            LifeTimesHand => 15.0,
            Cost | Power | Energy | Trash | PowerTimesEnergy => 10.0,
            Hand | Counter | Playable | PlayableCost | LeaderPower | Hits | DeckOut => 5.0,
            Characters | Attackers | LifeTimesEnergy => 3.0,
            StrongCharacters | DearCharacters | Rested => 2.0,
            _ => 1.0,
        }
    }

    /// What depends on cards that the other player hides.
    const HIDDEN: [PositionFeature; 4] = [PositionFeature::Counter, PositionFeature::Playable, PositionFeature::PlayableCost, PositionFeature::Danger];

    const STRONG: [CardKeyword; 4] = [CardKeyword::DoubleAttack, CardKeyword::Banish, CardKeyword::Evasive, CardKeyword::Steadfast];

    /// How much of each `seat` has.
    pub fn of(state: &GameState, seat: Seat, catalog: &Catalog) -> [f64; PositionFeature::COUNT] {
        use PositionFeature::*;
        let mut result = [0.0; PositionFeature::COUNT];
        let mut add = |feature: PositionFeature, amount: f64| result[feature as usize] += amount;
        let board = state.board(seat);
        let opponent = state.board(seat.opponent());
        let life = board.life.len() as i64;
        let energy = board.total_energy() - board.energy_deck;
        for i in 0..life {
            add(PositionFeature::ALL[i.min(4) as usize], 1.0);
        }
        let hand = board.hand.len() as i64;
        add(Hand, hand as f64);
        add(HandAboveSix, (hand - 6).max(0) as f64);
        let mut counter = 0;
        let mut dearest = 0;
        for card in &board.hand {
            counter += state.counter_of(card, catalog);
            let cost = catalog.card(card.card).cost.unwrap_or(0);
            // Two more Energy cards come before the next turn.
            if cost <= energy + 2 {
                add(Playable, 1.0);
                dearest = dearest.max(cost);
            }
        }
        add(Counter, counter as f64 / 1000.0);
        add(PlayableCost, dearest as f64);
        let own_leader = state.effective_power(seat, &board.leader, catalog);
        let their_leader = state.effective_power(seat.opponent(), &opponent.leader, catalog);
        add(LeaderPower, own_leader as f64 / 1000.0);
        let mut attackers = 0;
        let mut total = 0;
        for card in board.characters.iter() {
            let power = state.effective_power(seat, card, catalog);
            let cost = catalog.card(card.card).cost.unwrap_or(0);
            add(Characters, 1.0);
            add(Cost, cost as f64);
            add(Power, power as f64 / 1000.0);
            total += power.min(12000);
            if power >= 5000 {
                add(StrongCharacters, 1.0);
            }
            if cost >= 8 {
                add(DearCharacters, 1.0);
            }
            if state.has_keyword(card, CardKeyword::Blocker, catalog) {
                add(Blockers, 1.0);
            }
            for keyword in Self::STRONG {
                if state.has_keyword(card, keyword, catalog) {
                    add(Keywords, 1.0);
                }
            }
            if card.rested {
                add(Rested, 1.0);
            }
            if power >= their_leader && !state.has_keyword(card, CardKeyword::CannotAttack, catalog) {
                attackers += 1;
                add(Hits, ((power - their_leader) / 1000 + 1).min(5) as f64);
            }
        }
        add(Attackers, attackers as f64);
        add(Pressure, attackers as f64 / (1 + opponent.life.len() as i64) as f64);
        let mut threats = 1;
        for card in opponent.characters.iter() {
            if state.effective_power(seat.opponent(), card, catalog) >= own_leader {
                threats += 1;
            }
        }
        add(Danger, threats as f64 / ((1 + life) as f64 + counter as f64 / 2000.0));
        add(Energy, energy as f64);
        add(LifeTimesHand, (life * hand) as f64);
        add(LifeTimesEnergy, (life * energy) as f64 / 10.0);
        add(PowerTimesEnergy, (total * energy) as f64 / 10000.0);
        if board.stage.is_some() {
            add(Stage, 1.0);
        }
        let trashed = board.trash.iter().filter(|card| catalog.card(card.card).ctype == CardType::Character).count() as i64;
        add(Trash, trashed.min(10) as f64);
        add(DeckOut, (5 - board.deck.len() as i64).max(0) as f64);
        result
    }
}

/// Where the numbers of a network with `cards` cards are. Dart's
/// `NetworkLayout`.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct NetworkLayout {
    pub cards: usize,
    /// Sums in the first and in the second layer.
    pub first: usize,
    pub second: usize,
}

impl NetworkLayout {
    /// What the player whose view it is has, what the other one has, and what
    /// is going on.
    pub const DENSE: usize = 2 * PositionFeature::COUNT + SituationFeature::COUNT;

    pub fn dense_at(&self) -> usize {
        CardZone::COUNT * self.cards * self.first
    }
    pub fn hidden_at(&self) -> usize {
        self.dense_at() + Self::DENSE * self.first
    }
    pub fn value_at(&self) -> usize {
        self.hidden_at() + self.first * self.second + self.second
    }
    pub fn move_at(&self) -> usize {
        self.value_at() + self.second + Self::DENSE
    }
    /// What a move can be about.
    pub fn moves(&self) -> usize {
        MoveFeature::COUNT + CardRole::COUNT * self.cards
    }
    pub fn mix_at(&self) -> usize {
        self.move_at() + self.moves() * (self.second + 1)
    }
    pub fn top_at(&self) -> usize {
        self.mix_at() + self.moves() * self.second
    }
    pub fn length(&self) -> usize {
        self.top_at() + self.second
    }
    pub fn card_row(&self, zone: CardZone, card: usize) -> usize {
        (zone as usize * self.cards + card) * self.first
    }
    pub fn move_row(&self, feature: usize) -> usize {
        self.move_at() + feature * (self.second + 1)
    }
    pub fn mix_row(&self, feature: usize) -> usize {
        self.mix_at() + feature * self.second
    }
    /// Which row a move has because it is about the card at `card`.
    pub fn move_card(role: CardRole, card: usize) -> usize {
        MoveFeature::COUNT + card * CardRole::COUNT + role as usize
    }
}

/// Where each card of the catalog is in a network's list of cards.
pub struct Places {
    of: Vec<Option<u32>>,
    pub layout: NetworkLayout,
}

impl Places {
    /// `cards` is the network's list, by ID. Names that the catalog does not
    /// have, such as those of facts, only take up a place.
    pub fn new<'a>(catalog: &Catalog, cards: impl ExactSizeIterator<Item = &'a str>, first: usize, second: usize) -> Places {
        let mut of = vec![None; catalog.cards.len()];
        let count = cards.len();
        for (place, id) in cards.enumerate() {
            if let Some(card) = catalog.find(id) {
                of[card.index.0 as usize] = Some(place as u32);
            }
        }
        Places { of, layout: NetworkLayout { cards: count, first, second } }
    }

    pub fn of(&self, card: CardId) -> Option<usize> {
        self.of[card.0 as usize].map(|place| place as usize)
    }
}

/// What a network gets to see of a match. Dart's `NetworkInput`.
pub struct NetworkInput<'a> {
    pub places: &'a Places,
    pub catalog: &'a Catalog,
    /// Where the rows of the cards start.
    pub rows: Vec<i32>,
    pub dense: [f64; NetworkLayout::DENSE],
    /// The features of move `i` are from `move_starts[i]` to
    /// `move_starts[i + 1]`.
    pub move_starts: Vec<i32>,
    pub move_features: Vec<i32>,
    pub move_amounts: Vec<f64>,
    /// What `PositionFeature::of` gave for the player and for the other one
    /// at the last `read_state`.
    pub positions: Positions,
}

/// What both players have: `PositionFeature::of` for the one who reads and
/// for the other one.
pub type Positions = ([f64; PositionFeature::COUNT], [f64; PositionFeature::COUNT]);

/// Which of seven inputs stands for `lead`. The first one means behind.
fn steps_to(lead: i64) -> usize {
    if lead < 0 { 0 } else { 1 + (lead / 1000).min(5) as usize }
}

/// The seat whose deck the card `id` came from.
fn first_owner(id: Iid) -> Seat {
    match id.0 {
        1 => Seat::P1,
        2 => Seat::P2,
        n if n & 1 == 0 => Seat::P1,
        _ => Seat::P2,
    }
}

impl<'a> NetworkInput<'a> {
    pub fn new(places: &'a Places, catalog: &'a Catalog) -> NetworkInput<'a> {
        NetworkInput {
            places,
            catalog,
            rows: Vec::with_capacity(256),
            dense: [0.0; NetworkLayout::DENSE],
            move_starts: Vec::new(),
            move_features: Vec::new(),
            move_amounts: Vec::new(),
            positions: ([0.0; PositionFeature::COUNT], [0.0; PositionFeature::COUNT]),
        }
    }

    fn add_card(&mut self, zone: CardZone, card: CardId) {
        if let Some(place) = self.places.of(card) {
            self.rows.push(self.places.layout.card_row(zone, place) as i32);
        }
    }

    fn add_cards(&mut self, zone: CardZone, cards: &[Card]) {
        for card in cards {
            self.add_card(zone, card.card);
        }
    }

    /// What the cards that `board` has shown in its hand add as Counters.
    fn shown_counter(&self, state: &GameState, board: &Board) -> i64 {
        let mut shown = board.shown_in_hand.to_vec();
        let mut counter = 0;
        for card in &board.hand {
            if let Some(index) = shown.iter().position(|other| *other == card.card) {
                shown.remove(index);
                counter += state.counter_of(card, self.catalog);
            }
        }
        counter
    }

    /// Whether `card` has an ability for its player's turn that is not used
    /// up.
    fn can_still_use(&self, card: &Card) -> bool {
        self.catalog.card(card.card).abilities_for(AbilityTrigger::ActivateMain).iter().any(|ability| !card.used.contains(&ability.id))
    }

    /// Reads `state` as `seat` sees it, or with all cards if `sees_all`.
    pub fn read_state(&mut self, state: &GameState, seat: Seat, sees_all: bool) {
        self.read_state_with(state, seat, sees_all, None);
    }

    /// As `read_state`. `positions` are those of another input that has read
    /// the same `state` for the same `seat`, which saves working them out
    /// again.
    pub fn read_state_with(&mut self, state: &GameState, seat: Seat, sees_all: bool, positions: Option<&Positions>) {
        let catalog = self.catalog;
        self.rows.clear();
        let own = state.board(seat);
        let other = state.board(seat.opponent());
        self.add_card(CardZone::Leader, own.leader.card);
        self.add_card(CardZone::TheirLeader, other.leader.card);
        self.add_cards(CardZone::Hand, &own.hand);
        if sees_all {
            self.add_cards(CardZone::TheirHand, &other.hand);
        } else {
            for card in other.shown_in_hand.iter() {
                self.add_card(CardZone::TheirShown, *card);
            }
        }
        for card in own.characters.iter() {
            let zone = if card.rested {
                CardZone::Rested
            } else if state.active_player == seat && state.waits_to_attack(card, catalog) {
                CardZone::Waiting
            } else {
                CardZone::Play
            };
            self.add_card(zone, card.card);
        }
        for card in other.characters.iter() {
            self.add_card(if card.rested { CardZone::TheirRested } else { CardZone::TheirPlay }, card.card);
        }
        if let Some(stage) = &own.stage {
            self.add_card(CardZone::Stage, stage.card);
        }
        if let Some(stage) = &other.stage {
            self.add_card(CardZone::TheirStage, stage.card);
        }
        self.add_cards(CardZone::Trash, &own.trash);
        self.add_cards(CardZone::TheirTrash, &other.trash);

        let count = PositionFeature::COUNT;
        let (mine, theirs) = match positions {
            Some(known) => *known,
            None => (PositionFeature::of(state, seat, catalog), PositionFeature::of(state, seat.opponent(), catalog)),
        };
        self.positions = (mine, theirs);
        for (i, feature) in PositionFeature::ALL.iter().enumerate() {
            self.dense[i] = mine[i] / feature.size();
            self.dense[count + i] = theirs[i] / feature.size();
        }
        if !sees_all {
            for feature in PositionFeature::HIDDEN {
                self.dense[count + feature as usize] = 0.0;
            }
        }
        self.dense[2 * count..].fill(0.0);
        use SituationFeature as S;
        let mut situation = [0.0; SituationFeature::COUNT];
        let mut put = |feature: SituationFeature, amount: f64| situation[feature as usize] = amount;
        let flag = |is: bool| if is { 1.0 } else { 0.0 };
        put(S::Always, 1.0);
        put(S::OwnTurn, flag(state.active_player == seat));
        put(S::GoesFirst, flag(state.first_player == seat));
        put(S::Turn, state.turn_number.min(20) as f64 / 10.0);
        put(S::ActiveEnergy, own.active_energy as f64 / 5.0);
        put(S::TheirActiveEnergy, other.active_energy as f64 / 5.0);
        put(S::TheirHand, other.hand.len() as f64 / 5.0);
        if !other.shown_in_hand.is_empty() {
            put(S::TheirShown, other.shown_in_hand.len() as f64 / 5.0);
            put(S::TheirShownCounter, self.shown_counter(state, other) as f64 / 5000.0);
        }
        put(S::RestedEnergy, own.rested_energy as f64 / 5.0);
        put(S::EnergyDeck, own.energy_deck as f64 / 5.0);
        put(S::TheirEnergyDeck, other.energy_deck as f64 / 5.0);
        if state.active_player == seat {
            put(S::LeaderAbility, flag(self.can_still_use(&own.leader)));
            let usable = own.characters.iter().chain(&own.stage).filter(|card| self.can_still_use(card)).count();
            put(S::Abilities, usable as f64 / 3.0);
        }
        let mut ready = 0;
        let mut attached = 0;
        let mut coming = [0.0; 7];
        let mut to_beat = None;
        let active = state.board(state.active_player);
        let defending = state.active_player.opponent();
        let attacked = &state.board(defending).leader;
        for card in std::iter::once(&active.leader).chain(active.characters.iter()) {
            attached += card.attached_energy;
            if state.can_attack(card, catalog) {
                ready += 1;
                if !state.can_be_attacked(attacked, catalog, card) {
                    continue;
                }
                let to_beat = *to_beat.get_or_insert_with(|| state.effective_power(defending, attacked, catalog));
                let lead = state.effective_power(state.active_player, card, catalog) - to_beat;
                coming[steps_to(lead)] += 0.5;
            }
        }
        for (i, amount) in coming.into_iter().enumerate() {
            put(S::ALL[S::ComingBehind as usize + i], amount);
        }
        put(S::ReadyAttackers, ready as f64 / 3.0);
        put(S::AttachedEnergy, attached as f64 / 5.0);
        let mut in_battle = [None, None];
        if let Some(battle) = &state.battle {
            put(S::InBattle, 1.0);
            put(S::Defending, flag(battle.defender_seat == seat));
            put(S::Lead, self.lead_of(state, None).unwrap_or(0) as f64 / 5000.0);
            in_battle[0] = state.find_in_play(battle.attacker).map(|(_, card)| card.card);
            if let Some((_, card)) = state.find_in_play(battle.target) {
                in_battle[1] = Some(card.card);
                put(S::LeaderIsAttacked, flag(catalog.card(card.card).ctype == CardType::Leader));
            }
        }
        match &state.prompt {
            Some(Prompt::SelectTargets { .. }) => put(S::ChoosesTargets, 1.0),
            Some(Prompt::SelectFromRevealed { .. } | Prompt::ArrangeCards { .. }) => put(S::ChoosesCard, 1.0),
            Some(Prompt::ConfirmAbility { .. } | Prompt::ChooseOption { .. }) => put(S::Confirms, 1.0),
            Some(Prompt::Mulligan { .. } | Prompt::ChooseTurnOrder { .. }) => put(S::FirstHand, 1.0),
            Some(Prompt::LifeTrigger { .. }) => put(S::LifeTrigger, 1.0),
            None => {}
        }
        self.dense[2 * count..].copy_from_slice(&situation);
        if let Some(card) = in_battle[0] {
            self.add_card(CardZone::Attacking, card);
        }
        if let Some(card) = in_battle[1] {
            self.add_card(CardZone::Attacked, card);
        }
        if let Some(card) = self.asking_in(state) {
            self.add_card(CardZone::Asking, card);
        }
    }

    /// How far the attacker is ahead of the attacked card, or of `target`.
    fn lead_of(&self, state: &GameState, target: Option<Iid>) -> Option<i64> {
        let battle = state.battle.as_ref()?;
        let attacker = state.find_in_play(battle.attacker)?;
        let target = state.find_in_play(target.unwrap_or(battle.target))?;
        Some(state.effective_power(attacker.0, attacker.1, self.catalog) - state.effective_power(target.0, target.1, self.catalog))
    }

    /// The card whose ability waits for an answer.
    fn asking_in(&self, state: &GameState) -> Option<CardId> {
        match state.prompt.as_ref()? {
            Prompt::ConfirmAbility { trigger, .. } => Some(trigger.source_card),
            Prompt::LifeTrigger { life_card, .. } => Some(life_card.card),
            Prompt::SelectTargets { source, .. }
            | Prompt::ChooseOption { source, .. }
            | Prompt::SelectFromRevealed { source, .. }
            | Prompt::ArrangeCards { source, .. } => self.open_card(state, *source).map(|card| card.card),
            _ => None,
        }
    }

    /// The card `id`, if the player who chooses can see it.
    fn open_card<'s>(&self, state: &'s GameState, id: Iid) -> Option<&'s Card> {
        if id == Iid::NONE {
            return None;
        }
        let shown = match &state.prompt {
            Some(Prompt::SelectFromRevealed { revealed, .. }) => revealed.iter().find(|card| card.id == id),
            Some(Prompt::ArrangeCards { cards, .. }) => cards.iter().find(|card| card.id == id),
            _ => None,
        };
        if shown.is_some() {
            return shown;
        }
        let chooser = state.prompt.as_ref().map(Prompt::player);
        for seat in [Seat::P1, Seat::P2] {
            let board = state.board(seat);
            let found = board
                .in_play()
                .find(|card| card.id == id)
                .or_else(|| board.trash.iter().find(|card| card.id == id))
                .or_else(|| if Some(seat) == chooser { board.hand.iter().find(|card| card.id == id) } else { None })
                .or_else(|| board.life.iter().find(|card| card.id == id).filter(|card| card.face_up));
            if found.is_some() {
                return found;
            }
        }
        None
    }

    /// The power that the Event `card` can give to the attacked card.
    fn event_power(&self, state: &GameState, card: &Card) -> i64 {
        let attacked = state.battle.as_ref().map(|battle| battle.target);
        let mut power = 0;
        for ability in self.catalog.card(card.card).abilities_for(AbilityTrigger::Counter).iter().take(1) {
            for step in &ability.effects {
                if let (Step::ModifyPower(stat), Some(attacked)) = (step, attacked) {
                    if stat.delta > 0 && stat.aim.target.owner != TargetOwner::Opponent && state.is_choosable(attacked, &stat.aim.target, self.catalog, card.id) {
                        power += stat.delta;
                    }
                }
            }
        }
        power
    }

    fn step(behind: MoveFeature, lead: i64) -> MoveFeature {
        MoveFeature::ALL[behind as usize + steps_to(lead)]
    }

    /// Reads the `moves` that `seat` has in `state`. The simple bot would take
    /// the one at `usual`, which is `None` if the network gets no hint.
    pub fn read_moves(&mut self, state: &GameState, seat: Seat, moves: &[Action], usual: Option<usize>) {
        use MoveFeature as M;
        let catalog = self.catalog;
        let mut features: Vec<i32> = std::mem::take(&mut self.move_features);
        let mut amounts: Vec<f64> = std::mem::take(&mut self.move_amounts);
        let mut starts: Vec<i32> = std::mem::take(&mut self.move_starts);
        features.clear();
        amounts.clear();
        starts.clear();
        let own = state.board(seat);
        let other = state.board(seat.opponent());
        let asking = self.asking_in(state);
        let in_hand = |id: Iid| own.hand.iter().find(|card| card.id == id).unwrap_or_else(|| panic!("{} is not in the hand.", id.text()));
        let lead = if state.battle.is_none() { None } else { self.lead_of(state, None) };
        let card_of = |id: Iid| state.find_in_play(id).map(|(_, card)| card.card);
        for (at, action) in moves.iter().enumerate() {
            starts.push(features.len() as i32);
            // What the move is, and the cards that it is about, in the order
            // in which Dart writes them.
            let mut order: Vec<Result<(MoveFeature, f64), (CardRole, Option<CardId>, f64)>> = Vec::with_capacity(16);
            macro_rules! feature {
                ($feature:expr) => {
                    order.push(Ok(($feature, 1.0)))
                };
                ($feature:expr, $amount:expr) => {
                    order.push(Ok(($feature, $amount)))
                };
            }
            macro_rules! card {
                ($role:expr, $card:expr) => {
                    order.push(Err(($role, $card, 1.0)))
                };
                ($role:expr, $card:expr, $amount:expr) => {
                    order.push(Err(($role, $card, $amount)))
                };
            }
            if Some(at) == usual {
                feature!(M::Usual);
            }
            match action {
                Action::ChooseTurnOrder { go_first } => feature!(if *go_first { M::GoFirst } else { M::GoSecond }),
                Action::Mulligan { keep_hand } => feature!(if *keep_hand { M::KeepHand } else { M::NewHand }),
                Action::AttachEnergy { target, amount } => {
                    let (_, card) = state.find_in_play(*target).expect("the card that gets Energy");
                    feature!(M::Attach);
                    card!(CardRole::Attach, Some(card.card));
                    if card.id == own.leader.id {
                        feature!(M::AttachToLeader);
                    }
                    if !state.can_attack(card, catalog) {
                        feature!(M::AttachToRested);
                    } else {
                        let ahead = state.effective_power(seat, card, catalog) + 1000 * amount - state.effective_power(seat.opponent(), &other.leader, catalog);
                        feature!(Self::step(M::AttachedBehind, ahead));
                    }
                }
                Action::PlayCard { hand, trash_character } => {
                    let card = in_hand(*hand);
                    let cost = state.play_cost(seat, card, catalog);
                    card!(CardRole::Play, Some(card.card));
                    feature!(match catalog.card(card.card).ctype {
                        CardType::Event => M::PlayEvent,
                        CardType::Stage => M::PlayStage,
                        _ => M::PlayCharacter,
                    });
                    feature!(M::PlayCost, cost as f64 / 5.0);
                    feature!(M::EnergyLeft, (own.active_energy - cost) as f64 / 5.0);
                    if let Some(trashed) = trash_character {
                        feature!(M::ReplaceCharacter);
                        card!(CardRole::ChooseOwn, card_of(*trashed));
                    }
                }
                Action::ActivateAbility { source, .. } => {
                    feature!(M::Activate);
                    card!(CardRole::Activate, card_of(*source));
                    if *source == own.leader.id {
                        feature!(M::ActivateLeader);
                        feature!(M::ActivateWithEnergyDeck, own.energy_deck as f64 / 5.0);
                    }
                }
                Action::DeclareAttack { attacker, target } => {
                    let (_, attacker) = state.find_in_play(*attacker).expect("the attacker");
                    let (_, target) = state.find_in_play(*target).expect("the attacked card");
                    let ahead = state.effective_power(seat, attacker, catalog) - state.effective_power(seat.opponent(), target, catalog);
                    if attacker.id == own.leader.id {
                        feature!(M::AttackerIsLeader);
                    }
                    if target.id == other.leader.id {
                        feature!(M::AttackLeader);
                        feature!(Self::step(M::LeaderBehind, ahead));
                        card!(CardRole::AttackLeaderWith, Some(attacker.card));
                    } else {
                        feature!(M::AttackCharacter);
                        feature!(Self::step(M::CharacterBehind, ahead));
                        card!(CardRole::AttackWith, Some(attacker.card));
                        card!(CardRole::Attack, Some(target.card));
                    }
                }
                Action::DeclareBlocker { blocker: None } => {
                    feature!(M::NoBlock);
                    feature!(Self::step(M::DefenseHolds, lead.unwrap_or(0)));
                }
                Action::DeclareBlocker { blocker: Some(blocker) } => {
                    feature!(M::Block);
                    feature!(Self::step(M::DefenseHolds, self.lead_of(state, Some(*blocker)).unwrap_or(0)));
                    card!(CardRole::Block, card_of(*blocker));
                }
                Action::PlayCounter { hand } => {
                    let card = in_hand(*hand);
                    let amount = state.counter_of(card, catalog);
                    card!(CardRole::Counter, Some(card.card));
                    if amount > 0 {
                        feature!(M::CounterCard);
                        feature!(M::CounterAmount, amount as f64 / 1000.0);
                        feature!(Self::step(M::DefenseHolds, lead.unwrap_or(0) - amount));
                    } else {
                        feature!(M::CounterEvent);
                        let power = self.event_power(state, card);
                        feature!(M::EventAmount, power as f64 / 1000.0);
                        if lead.unwrap_or(0) - power < 0 {
                            feature!(M::EventStops);
                        }
                    }
                }
                Action::PassCounter => {
                    feature!(M::PassCounter);
                    feature!(Self::step(M::DefenseHolds, lead.unwrap_or(0)));
                }
                Action::ResolveLifeTrigger { activate } => {
                    feature!(if *activate { M::UseTrigger } else { M::LeaveTrigger });
                    card!(if *activate { CardRole::Use } else { CardRole::Refuse }, asking);
                }
                Action::SelectTargets { targets } => {
                    if targets.is_empty() {
                        feature!(M::ChooseNothing);
                        card!(CardRole::Refuse, asking);
                    }
                    for id in targets {
                        if *id == Iid::ACTIVE_ENERGY || *id == Iid::RESTED_ENERGY {
                            feature!(if *id == Iid::ACTIVE_ENERGY { M::ReturnActive } else { M::ReturnRested });
                            continue;
                        }
                        // Instances start with the seat that owned them from
                        // the start.
                        let is_own = first_owner(*id) == seat;
                        feature!(if is_own { M::ChooseOwn } else { M::ChooseTheirs });
                        card!(if is_own { CardRole::ChooseOwn } else { CardRole::ChooseTheirs }, self.open_card(state, *id).map(|card| card.card));
                        if let Some((owner, card)) = state.find_in_play(*id) {
                            let power = state.effective_power(owner, card, catalog) as f64 / 5000.0;
                            if owner == seat {
                                let fights = state.battle.as_ref().is_some_and(|battle| *id == battle.attacker || *id == battle.target)
                                    || state.active_player == seat && state.can_attack(card, catalog);
                                feature!(if fights { M::ChosenFights } else { M::ChosenIdle });
                                feature!(M::ChosenPower, power);
                            } else {
                                feature!(M::ChosenTheirPower, power);
                                if card.rested {
                                    feature!(M::ChosenRested);
                                }
                            }
                        }
                    }
                }
                Action::SelectRevealed { chosen } => {
                    feature!(if chosen.is_none() { M::TakeNothing } else { M::Take });
                    card!(CardRole::Take, chosen.and_then(|id| self.open_card(state, id)).map(|card| card.card));
                }
                Action::ConfirmAbility { use_it, index, .. } => {
                    feature!(if *use_it { M::Use } else { M::Refuse });
                    let about = match (&state.prompt, index) {
                        (Some(Prompt::ConfirmAbility { others, .. }), Some(index)) if *index > 0 => Some(others[*index as usize - 1].source_card),
                        _ => asking,
                    };
                    card!(if *use_it { CardRole::Use } else { CardRole::Refuse }, about);
                }
                Action::ChooseOption { index } => {
                    let index = *index;
                    feature!(MoveFeature::ALL[M::Option1 as usize + index.min(3) as usize]);
                    card!(if index == 0 { CardRole::Use } else { CardRole::Refuse }, asking);
                    if index > 0 {
                        card!(CardRole::ALL[CardRole::Option2 as usize + (index - 1).min(2) as usize], asking);
                    }
                    if index > 3 {
                        feature!(M::Option5, (index - 3) as f64);
                    }
                    if let Some(Prompt::ChooseOption { how_many: true, labels, target_id, .. }) = &state.prompt {
                        let amount = labels.len() as i64 - 1 - index;
                        feature!(M::HowMany, amount as f64 / 3.0);
                        if let Some(target) = target_id {
                            if amount > 0 {
                                card!(CardRole::Gets, card_of(*target));
                            }
                        }
                    }
                }
                Action::ArrangeCards { top, bottom } => {
                    // What comes sooner counts more.
                    for (i, id) in top.iter().enumerate() {
                        card!(CardRole::Top, self.open_card(state, *id).map(|card| card.card), 1.0 / (1 + i) as f64);
                    }
                    for id in bottom {
                        card!(CardRole::Bottom, self.open_card(state, *id).map(|card| card.card));
                    }
                }
                Action::EndMainPhase => {
                    feature!(M::EndTurn);
                    feature!(M::EndTurnWithEnergy, own.active_energy as f64 / 5.0);
                    let ready = std::iter::once(&own.leader).chain(own.characters.iter()).filter(|card| state.can_attack(card, catalog)).count();
                    feature!(M::EndTurnWithAttackers, ready as f64 / 3.0);
                }
                Action::Concede => {}
            }
            for entry in order {
                match entry {
                    Ok((feature, amount)) => {
                        features.push(feature as usize as i32);
                        amounts.push(amount);
                    }
                    Err((role, card, amount)) => {
                        if let Some(place) = card.and_then(|card| self.places.of(card)) {
                            features.push(NetworkLayout::move_card(role, place) as i32);
                            amounts.push(amount);
                        }
                    }
                }
            }
        }
        starts.push(features.len() as i32);
        self.move_features = features;
        self.move_amounts = amounts;
        self.move_starts = starts;
    }
}

/// More ways to choose than this are only there for a part of them.
const MOST_CHOICES: usize = 1000;
/// How many sets of cards to look at for them, also those that do not fit.
const MOST_SETS: usize = 20000;

/// What a copy of the card `id` is called, if a copy is just as good: the
/// card of each instance in the hand, in the trash, and among revealed cards.
///
/// Dart compares names as text. Here a name is the card itself, which is
/// the same for the same cards and takes no time to make.
fn out_of_play(state: &GameState, seat: Seat) -> impl Fn(Iid) -> Option<CardId> {
    let board = state.board(seat);
    let mut known: Vec<(Iid, CardId)> = board.hand.iter().chain(board.trash.iter()).map(|card| (card.id, card.card)).collect();
    if let Some(Prompt::SelectFromRevealed { revealed, .. }) = &state.prompt {
        known.extend(revealed.iter().map(|card| (card.id, card.card)));
    }
    // The last one counts, as in Dart's map.
    move |id| known.iter().rposition(|(known, _)| *known == id).map(|at| known[at].1)
}

/// The moves that a free network chooses from: those of `legal` but to
/// concede, and to use an ability again in this turn that costs nothing. Who
/// may choose several targets also gets all the ways to do that, of which
/// `legal` has only a few. Dart's `PlanningBot.freeMoves`.
pub fn free_moves(legal: Vec<Action>, state: &GameState, catalog: &Catalog) -> Vec<Action> {
    let had_any = !legal.is_empty();
    let mut moves: Vec<Action> = legal
        .into_iter()
        .filter(|action| match action {
            Action::Concede => false,
            Action::ActivateAbility { source, ability_id } => {
                let (_, card) = state.find_in_play(*source).expect("the card with the ability");
                !card.used.iter().any(|used| **used == **ability_id)
            }
            Action::SelectTargets { targets } => targets.len() < 2,
            _ => true,
        })
        .collect();
    if had_any && matches!(&state.prompt, Some(Prompt::SelectTargets { max_targets, .. }) if *max_targets > 1) {
        moves.extend(several_targets(state, catalog));
    }
    moves
}

/// Every choice of two or more cards that answers the prompt, from the
/// smallest on. Copies of a card out of play are the same.
fn several_targets(state: &GameState, catalog: &Catalog) -> Vec<Action> {
    let Some(Prompt::SelectTargets { player, candidates, min_targets, max_targets, pending_effect, .. }) = &state.prompt else { unreachable!() };
    let copy_of = out_of_play(state, *player);
    let name_of = |id: Iid| copy_of(id).map_or(Name::Card(id), Name::Copy);
    let mut groups: Vec<(Name, Vec<Iid>)> = Vec::new();
    for id in candidates {
        let name = name_of(*id);
        match groups.iter_mut().find(|(known, _)| *known == name) {
            Some((_, ids)) => ids.push(*id),
            None => groups.push((name, vec![*id])),
        }
    }
    let target = match pending_effect {
        // This is about who makes room.
        Step::PlayCard { chosen_id: Some(_), .. } => None,
        step => step.targeted().map(|targeted| targeted.target),
    };
    let fits = |ids: &[Iid]| target.is_none_or(|target| state.fit_together(target, ids, catalog));
    // One more card can bring a total down again only if its power is below 0.
    let stays_too_much = target.is_some_and(|target| target.max_total_power.is_none()) || target.is_none();

    struct Walk<'a> {
        cards: &'a [(Name, Vec<Iid>)],
        found: Vec<Action>,
        sets: usize,
        stays_too_much: bool,
    }
    impl Walk<'_> {
        fn is_too_much(&self) -> bool {
            self.found.len() >= MOST_CHOICES || self.sets >= MOST_SETS
        }
        fn walk(&mut self, group: usize, left: usize, chosen: &[Iid], fits: &dyn Fn(&[Iid]) -> bool) {
            if left == 0 {
                if fits(chosen) {
                    self.found.push(Action::SelectTargets { targets: chosen.to_vec() });
                }
                return;
            }
            for i in group..self.cards.len() {
                for n in 1..=left.min(self.cards[i].1.len()) {
                    let mut more = chosen.to_vec();
                    more.extend(&self.cards[i].1[..n]);
                    self.sets += 1;
                    if self.is_too_much() || self.stays_too_much && !fits(&more) {
                        break;
                    }
                    self.walk(i + 1, left - n, &more, fits);
                }
            }
        }
    }
    let least = (*min_targets).max(2) as usize;
    let most = (*max_targets).min(candidates.len() as i64).max(0) as usize;
    let mut walk = Walk { cards: &groups, found: Vec::new(), sets: 0, stays_too_much };
    for size in least..=most {
        walk.walk(0, size, &[], &fits);
    }
    if !walk.is_too_much() {
        return walk.found;
    }
    // The first ones would always leave out the same cards.
    let mut rng = Rng::new(state.rng_state as i64 ^ state.sequence);
    let mut some: Vec<(Vec<Name>, Action)> = Vec::new();
    for i in 0..MOST_CHOICES {
        let mut mixed = candidates.clone();
        rng.shuffle(&mut mixed);
        let size = least + i % (most - least + 1);
        let mut chosen: Vec<Iid> = Vec::new();
        for id in mixed {
            if chosen.len() < size {
                chosen.push(id);
                if !fits(&chosen) {
                    chosen.pop();
                }
            }
        }
        if chosen.len() >= least {
            let mut key: Vec<Name> = chosen.iter().map(|id| name_of(*id)).collect();
            key.sort();
            if !some.iter().any(|(known, _)| *known == key) {
                some.push((key, Action::SelectTargets { targets: chosen }));
            }
        }
    }
    some.into_iter().map(|(_, action)| action).collect()
}

/// `legal` without a second move that does the same with a copy of a card.
/// The first is the one at `usual`. Dart's `PlanningBot.distinctMoves`.
pub fn distinct_moves<'a>(state: &GameState, seat: Seat, legal: &'a [Action], usual: usize, catalog: &Catalog) -> Vec<Action> {
    let _ = catalog;
    let copy_of = out_of_play(state, seat);
    let name_of = |id: Iid| copy_of(id).map_or(Name::Card(id), Name::Copy);
    // What Dart writes as text: moves with the same text are the same here.
    let key_of = |action: &'a Action| match action {
        Action::PlayCard { hand, trash_character } => MoveKey::Play(copy_of(*hand), *trash_character),
        Action::PlayCounter { hand } => MoveKey::Counter(copy_of(*hand)),
        Action::SelectTargets { targets } => {
            let mut names: Vec<Name> = targets.iter().map(|id| name_of(*id)).collect();
            names.sort();
            MoveKey::Targets(names)
        }
        Action::SelectRevealed { chosen } => MoveKey::Take(chosen.map(name_of)),
        other => MoveKey::Other(other),
    };
    let mut seen: HashSet<MoveKey, std::hash::BuildHasherDefault<Mixer>> = HashSet::with_capacity_and_hasher(legal.len(), Default::default());
    seen.insert(key_of(&legal[usual]));
    let mut moves = vec![legal[usual].clone()];
    for action in legal {
        if !matches!(action, Action::Concede) && seen.insert(key_of(action)) {
            moves.push(action.clone());
        }
    }
    moves
}

/// What a card is called among the moves: a copy out of play by its card,
/// any other by itself.
#[derive(Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
enum Name {
    Copy(CardId),
    Card(Iid),
}

/// Two moves with the same key do the same.
#[derive(PartialEq, Eq, Hash)]
enum MoveKey<'a> {
    Play(Option<CardId>, Option<Iid>),
    Counter(Option<CardId>),
    Targets(Vec<Name>),
    Take(Option<Name>),
    Other(&'a Action),
}

/// Mixes numbers faster than the usual one, which guards against somebody who
/// chooses them to be slow to tell apart. Nobody does that with moves.
#[derive(Default)]
struct Mixer(u64);

impl std::hash::Hasher for Mixer {
    fn write(&mut self, bytes: &[u8]) {
        for part in bytes.chunks(8) {
            let mut eight = [0; 8];
            eight[..part.len()].copy_from_slice(part);
            self.write_u64(u64::from_le_bytes(eight));
        }
    }

    fn write_u64(&mut self, x: u64) {
        self.0 = (self.0.rotate_left(5) ^ x).wrapping_mul(0x517c_c1b7_2722_0a95);
    }

    fn finish(&self) -> u64 {
        self.0 ^ self.0 >> 32
    }
}
