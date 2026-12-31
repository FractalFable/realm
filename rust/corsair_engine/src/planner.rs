//! The bot that looks ahead: Dart's `PlanningBot.decide` for a free network
//! without a style (`PlanningWeights.isFree`, `BotStyle.balanced`), which is
//! the bot that the training makes.
//!
//! It plays every move that it thinks about to the end of the turn, several
//! times with other guesses of the hidden cards, and takes the one that ends
//! best. The same state gives the same move as in Dart, and the same scores
//! to the last bit: every sum is added up in Dart's order.
//!
//! Not here: bots without a network or with rules of their own (`SoloBot`),
//! styles, and reading a network from JSON. The networks come as they are
//! after `BotNetwork.forCards` for the cards of the match.

use crate::action::Action;
use crate::bot::{distinct_moves, free_moves, MoveFeature, NetworkInput, Places};
use crate::catalog::{CardId, Catalog};
use crate::engine::Engine;
use crate::ids::{Iid, Seat};
use crate::rng::Rng;
use crate::state::{Board, Card, GameState, Prompt};

/// How much a better chance to win counts against a hunch of the network,
/// for each guess of the hidden cards. Dart's `PlanningBot._trust`.
const TRUST: f64 = 50.0;
/// The most guesses that `TRUST` counts.
const MOST_GUESSES: usize = 6;

/// How long the bot thinks about one decision. Dart's `PlanningEffort`.
#[derive(Clone, Copy, Debug)]
pub struct Effort {
    /// Guesses of the hidden cards. Every move is tried with each of them.
    pub guesses: usize,
    /// Different moves that it compares.
    pub moves: usize,
}

impl Default for Effort {
    fn default() -> Effort {
        Effort { guesses: 3, moves: 8 }
    }
}

/// The numbers of a network and where its cards are. Dart's `BotNetwork`.
pub struct Network {
    pub places: Places,
    /// The numbers, which are stored with 32 bits, as the 64 bits that every
    /// sum is worked out with.
    pub values: Vec<f64>,
}

impl Network {
    pub fn new(places: Places, values: Vec<f32>) -> Network {
        assert_eq!(places.layout.length(), values.len(), "a network of another size than its cards say");
        Network { places, values: values.into_iter().map(f64::from).collect() }
    }

    /// One that knows nothing yet. Dart's `BotNetwork.untrained`, which sorts
    /// the cards first: `cards` has to be sorted already.
    pub fn untrained<'a>(catalog: &Catalog, cards: impl ExactSizeIterator<Item = &'a str>, seed: i64, first: usize, second: usize) -> Network {
        let places = Places::new(catalog, cards, first, second);
        let layout = &places.layout;
        let mut values = vec![0f32; layout.length()];
        let mut rng = Rng::new(seed);
        let mut fill = |from: usize, to: usize, size: f64| {
            for value in &mut values[from..to] {
                *value = ((rng.next_u32() as f64 / 2_147_483_648.0 - 1.0) * size) as f32;
            }
        };
        fill(0, layout.hidden_at(), 0.1);
        fill(layout.hidden_at(), layout.value_at(), 0.2);
        fill(layout.mix_at(), layout.top_at(), 0.1);
        values[layout.move_row(MoveFeature::Usual as usize) + second] = 1.0;
        Network::new(places, values)
    }
}

/// Both layers of a network for one state. Dart's `NetworkRun`, one number at
/// a time, which gives the same as two at a time.
pub struct NetworkRun<'a> {
    network: &'a Network,
    first_sums: Vec<f64>,
    second_sums: Vec<f64>,
    mixed: Vec<f64>,
    active: Vec<usize>,
    /// What each feature of a move adds by itself, and in which call of
    /// `scores_of` that was worked out.
    part_of: Vec<f64>,
    round_of: Vec<u32>,
    round: u32,
}

impl<'a> NetworkRun<'a> {
    pub fn new(network: &'a Network) -> NetworkRun<'a> {
        let layout = &network.places.layout;
        NetworkRun {
            network,
            first_sums: vec![0.0; layout.first],
            second_sums: vec![0.0; layout.second],
            mixed: vec![0.0; layout.second],
            active: Vec::with_capacity(layout.second),
            part_of: vec![0.0; layout.moves()],
            round_of: vec![0; layout.moves()],
            round: 0,
        }
    }

    /// Works out both layers for the state in `input`.
    pub fn read_state(&mut self, input: &NetworkInput) {
        let layout = &self.network.places.layout;
        let (first, second) = (layout.first, layout.second);
        let values = &self.network.values[..];
        let sums = &mut self.first_sums[..];
        sums.fill(0.0);
        for &row in &input.rows {
            let row = row as usize;
            for (sum, value) in sums.iter_mut().zip(&values[row..row + first]) {
                *sum += *value;
            }
        }
        let mut row = layout.dense_at();
        for &amount in &input.dense {
            if amount != 0.0 {
                for (sum, value) in sums.iter_mut().zip(&values[row..row + first]) {
                    *sum += amount * *value;
                }
            }
            row += first;
        }
        let added = layout.hidden_at() + first * second;
        for (sum, value) in self.second_sums.iter_mut().zip(&values[added..added + second]) {
            *sum = *value;
        }
        let mut row = layout.hidden_at();
        for &sum in sums.iter() {
            if sum > 0.0 {
                for (to, value) in self.second_sums.iter_mut().zip(&values[row..row + second]) {
                    *to += sum * *value;
                }
            }
            row += second;
        }
        for sum in &mut self.second_sums {
            // Also for no number, as `Float64x2.max` and `< 0` both leave it
            // only where Dart does: the plain loop keeps it, so this does.
            if *sum < 0.0 {
                *sum = 0.0;
            }
        }
    }

    /// How far the player is ahead. 0 is an even match.
    pub fn lead_of(&self, input: &NetworkInput) -> f64 {
        let layout = &self.network.places.layout;
        let values = &self.network.values[..];
        let at = layout.value_at();
        let mut sum = 0.0;
        for (j, second) in self.second_sums.iter().enumerate() {
            sum += second * values[at + j];
        }
        for (i, dense) in input.dense.iter().enumerate() {
            sum += dense * values[at + layout.second + i];
        }
        sum
    }

    /// How good each move in `input` looks.
    pub fn scores_of(&mut self, input: &NetworkInput) -> Vec<f64> {
        let layout = &self.network.places.layout;
        let second = layout.second;
        let (move_at, mix_at, top_at) = (layout.move_at(), layout.mix_at(), layout.top_at());
        let values = &self.network.values[..];
        // The others would only add 0.
        self.active.clear();
        for (j, sum) in self.second_sums.iter().enumerate() {
            if *sum != 0.0 {
                self.active.push(j);
            }
        }
        self.round += 1;
        let starts = &input.move_starts;
        let mut result = Vec::with_capacity(starts.len() - 1);
        for m in 0..starts.len() - 1 {
            let mut sum = 0.0;
            self.mixed.copy_from_slice(&self.second_sums);
            for f in starts[m] as usize..starts[m + 1] as usize {
                let amount = input.move_amounts[f];
                let feature = input.move_features[f] as usize;
                if self.round_of[feature] != self.round {
                    self.round_of[feature] = self.round;
                    let row = move_at + feature * (second + 1);
                    let mut part = values[row + second];
                    for &j in &self.active {
                        part += self.second_sums[j] * values[row + j];
                    }
                    self.part_of[feature] = part;
                }
                let mix_row = mix_at + feature * second;
                for (to, value) in self.mixed.iter_mut().zip(&values[mix_row..mix_row + second]) {
                    *to += amount * *value;
                }
                sum += self.part_of[feature] * amount;
            }
            for (j, mixed) in self.mixed.iter().enumerate() {
                if *mixed > 0.0 {
                    sum += mixed * values[top_at + j];
                }
            }
            result.push(sum);
        }
        result
    }
}

/// A network with what it reads. Dart's `_Sense`.
struct Sense<'a> {
    input: NetworkInput<'a>,
    run: NetworkRun<'a>,
}

impl<'a> Sense<'a> {
    fn new(network: &'a Network, catalog: &'a Catalog) -> Sense<'a> {
        Sense { input: NetworkInput::new(&network.places, catalog), run: NetworkRun::new(network) }
    }

    fn scores_of(&mut self, state: &GameState, seat: Seat, moves: &[Action]) -> Vec<f64> {
        self.input.read_state(state, seat, false);
        self.input.read_moves(state, seat, moves, None);
        self.run.read_state(&self.input);
        self.run.scores_of(&self.input)
    }
}

/// What made the bot choose its move. Dart's `MoveReason`, as far as a free
/// bot without a style gives them.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Why {
    OnlyMove,
    Rules,
    Compared,
}

impl Why {
    pub fn name(self) -> &'static str {
        match self {
            Why::OnlyMove => "onlyMove",
            Why::Rules => "rules",
            Why::Compared => "compared",
        }
    }
}

/// What the bot found out about one decision. Dart's `PlannedMove`.
pub struct Planned {
    /// The moves that it compared, the best first.
    pub moves: Vec<Action>,
    pub scores: Vec<f64>,
    /// How likely each of `moves` wins, from 0 to 1.
    pub chances: Vec<f64>,
    pub why: Why,
}

/// `double.compareTo` of Dart: no number is above all, and -0 below 0.
fn compare(a: f64, b: f64) -> std::cmp::Ordering {
    use std::cmp::Ordering::*;
    if a < b {
        Less
    } else if a > b {
        Greater
    } else if a == b {
        if a == 0.0 {
            // -0 is below 0.
            b.is_sign_negative().cmp(&a.is_sign_negative())
        } else {
            Equal
        }
    } else if a.is_nan() {
        if b.is_nan() {
            Equal
        } else {
            Greater
        }
    } else {
        Less
    }
}

/// The instances of the cards that `prompt` shows to the player who chooses.
fn shown_in(prompt: &Option<Prompt>) -> Vec<Iid> {
    match prompt {
        Some(Prompt::SelectFromRevealed { revealed, .. }) => revealed.iter().map(|card| card.id).collect(),
        Some(Prompt::ArrangeCards { cards, .. }) => cards.iter().map(|card| card.id).collect(),
        _ => Vec::new(),
    }
}

/// Dart's `PlanningBot`.
pub struct Planner<'a> {
    catalog: &'a Catalog,
    engine: Engine<'a>,
    pub effort: Effort,
    sense: Sense<'a>,
    judge: Option<Sense<'a>>,
}

impl<'a> Planner<'a> {
    /// `network` chooses the moves. `judge` says who is ahead, and without
    /// one `network` does. Both have rows for all cards of the match.
    pub fn new(catalog: &'a Catalog, network: &'a Network, judge: Option<&'a Network>, effort: Effort) -> Planner<'a> {
        assert!(effort.guesses > 0 && effort.moves > 0, "It needs something to compare.");
        Planner {
            catalog,
            engine: Engine::new(catalog, false),
            effort,
            sense: Sense::new(network, catalog),
            judge: judge.map(|judge| Sense::new(judge, catalog)),
        }
    }

    /// A legal action for `seat` in `state`. The same state always gives the
    /// same action.
    pub fn choose_action(&mut self, state: &GameState, seat: Seat) -> Action {
        self.decide(state, seat).moves.swap_remove(0)
    }

    /// `choose_action`, with what the bot thinks of the other moves.
    pub fn decide(&mut self, state: &GameState, seat: Seat) -> Planned {
        let catalog = self.catalog;
        let legal = free_moves(self.engine.legal_actions(state, seat), state, catalog);
        if legal.len() == 1 {
            return Planned { moves: legal, scores: vec![0.0], chances: Vec::new(), why: Why::OnlyMove };
        }
        if matches!(state.prompt, Some(Prompt::ChooseTurnOrder { .. })) {
            let (mut moves, _) = self.likely_moves(state, seat, legal);
            moves.truncate(1);
            return Planned { moves, scores: vec![0.0], chances: Vec::new(), why: Why::Rules };
        }
        let distinct = distinct_moves(state, seat, &legal, 0, catalog);
        let (moves, hunches) = self.likely_moves(state, seat, distinct);
        if moves.len() == 1 {
            return Planned { moves, scores: vec![0.0], chances: Vec::new(), why: Why::OnlyMove };
        }
        let mut rng = Rng::new(state.rng_state as i64 ^ state.sequence.wrapping_mul(7919) ^ if seat == Seat::P1 { 1 } else { 2 });
        // Warm up, because near seeds start alike.
        for _ in 0..4 {
            rng.next_u32();
        }
        let mut sums = vec![0.0f64; moves.len()];
        let mut tries = vec![0u32; moves.len()];
        let mut left: Vec<usize> = (0..moves.len()).collect();
        let guesses = self.effort.guesses;
        let most = guesses.min(MOST_GUESSES) as f64;
        // How good a move is after its tries. A hunch settles what they leave
        // open.
        let worth = |sums: &[f64], tries: &[u32], i: usize| sums[i] / tries[i] as f64 * TRUST * most + hunches[i];
        for guess in 0..guesses {
            let world = self.guess(state, seat, &mut rng);
            for &i in &left {
                tries[i] += 1;
                sums[i] += match self.engine.apply_action(&world, seat, &moves[i]) {
                    Ok(result) => self.play_out(result, seat, state.turn_number, state.active_player),
                    Err(_) => 0.0,
                };
            }
            // The worse half is out after a third of the guesses.
            if guess + 1 == guesses.div_ceil(3) && guess + 1 < guesses && left.len() > 3 {
                left.sort_by(|&a, &b| compare(worth(&sums, &tries, b), worth(&sums, &tries, a)).then(a.cmp(&b)));
                left.truncate(left.len().div_ceil(2));
            }
        }
        let by_worth = |a: &usize, b: &usize| compare(worth(&sums, &tries, *b), worth(&sums, &tries, *a)).then(a.cmp(b));
        left.sort_by(by_worth);
        let mut out: Vec<usize> = (0..moves.len()).filter(|i| !left.contains(i)).collect();
        out.sort_by(by_worth);
        // What is out had fewer tries, so it never counts as better than the
        // rest.
        let least = worth(&sums, &tries, *left.last().expect("a move is left"));
        let mut scores: Vec<f64> = left.iter().map(|&i| worth(&sums, &tries, i)).collect();
        // `math.min` of Dart: no number if one of them is none.
        scores.extend(out.iter().map(|&i| {
            let own = worth(&sums, &tries, i);
            if own.is_nan() || least.is_nan() {
                f64::NAN
            } else if own < least || (own == least && own.is_sign_negative()) {
                own
            } else {
                least
            }
        }));
        let order: Vec<usize> = left.into_iter().chain(out).collect();
        Planned {
            chances: order.iter().map(|&i| sums[i] / tries[i] as f64).collect(),
            moves: order.iter().map(|&i| moves[i].clone()).collect(),
            scores,
            why: Why::Compared,
        }
    }

    /// The moves of `distinct` that look best to the network, and how good.
    fn likely_moves(&mut self, state: &GameState, seat: Seat, distinct: Vec<Action>) -> (Vec<Action>, Vec<f64>) {
        let scores = self.sense.scores_of(state, seat, &distinct);
        let mut order: Vec<usize> = (0..distinct.len()).collect();
        order.sort_by(|&a, &b| compare(scores[b], scores[a]).then(a.cmp(&b)));
        order.truncate(self.effort.moves);
        (order.iter().map(|&i| distinct[i].clone()).collect(), order.iter().map(|&i| scores[i]).collect())
    }

    /// What the bot does while it plays a turn through in its head.
    fn quick_move(&mut self, state: &GameState, seat: Seat) -> Action {
        let mut all = self.engine.legal_actions(state, seat);
        if all.len() == 1 {
            return all.swap_remove(0);
        }
        let mut legal = free_moves(all, state, self.catalog);
        if legal.len() == 1 {
            return legal.swap_remove(0);
        }
        let scores = self.sense.scores_of(state, seat, &legal);
        let mut best = 0;
        for i in 1..scores.len() {
            if scores[i] > scores[best] {
                best = i;
            }
        }
        legal.swap_remove(best)
    }

    /// `state` with other cards in all places that `seat` can't see.
    fn guess(&self, state: &GameState, seat: Seat, rng: &mut Rng) -> GameState {
        // What a choice shows is known.
        let known = shown_in(&state.prompt);
        let catalog = self.catalog;
        let mut world = state.clone();
        for of in [Seat::P1, Seat::P2] {
            let hides_hand = seat != of;
            let board: &Board = state.board(of);
            let is_hidden = |card: &Card| !card.face_up && !known.contains(&card.id);
            let places: Vec<&[Card]> = if hides_hand { vec![&board.hand[..], &board.deck[..], &board.life[..]] } else { vec![&board.deck[..], &board.life[..]] };
            // What the opponent has shown stays in their hand.
            let mut shown: Vec<CardId> = if hides_hand { board.shown_in_hand.to_vec() } else { Vec::new() };
            let forget = |cards: &mut Vec<CardId>, card: CardId| {
                if let Some(index) = cards.iter().position(|other| *other == card) {
                    cards.remove(index);
                }
            };
            for card in board.hand.iter().filter(|card| known.contains(&card.id)) {
                forget(&mut shown, card.card);
            }
            // Sorted first, so that where the cards are has no part in it.
            let mut ids: Vec<CardId> = places.iter().flat_map(|place| place.iter()).filter(|card| is_hidden(card)).map(|card| card.card).collect();
            ids.sort_by(|a, b| catalog.card(*a).id.cmp(&catalog.card(*b).id));
            for card in &shown {
                forget(&mut ids, *card);
            }
            rng.shuffle(&mut ids);
            // The hand comes first.
            let mut next = shown.into_iter().chain(ids);
            let mut filled = |place: &[Card]| -> Vec<Card> {
                place.iter().map(|card| if is_hidden(card) { Card::new(card.id, next.next().expect("a card for each hidden one")) } else { card.clone() }).collect()
            };
            let hand = hides_hand.then(|| filled(&board.hand));
            let deck = filled(&board.deck);
            let life = filled(&board.life);
            let to = world.board_mut(of);
            if let Some(hand) = hand {
                to.hand = hand.into();
            }
            to.deck = deck.into();
            to.life = life.into();
        }
        world.rng_state = rng.next_u32();
        world.log = Default::default();
        world
    }

    /// How well `start` turns out for `seat`, from 0 to 1, when both players
    /// go on with their quick moves until `turn` is over. `mover` is the
    /// player whose turn it was before the move.
    fn play_out(&mut self, start: GameState, seat: Seat, turn: i64, mover: Seat) -> f64 {
        let mut state = start;
        let mut i = 0;
        // An extra turn belongs to the plan.
        while i < 200 && !state.is_game_over() && (state.turn_number <= turn || state.turn_number == turn + 1 && state.active_player == mover) {
            let actor = state.prompt.as_ref().map(Prompt::player).or(state.battle.as_ref().map(|battle| battle.defender_seat)).unwrap_or(state.active_player);
            let action = self.quick_move(&state, actor);
            match self.engine.apply_action(&state, actor, &action) {
                Ok(next) => state = next,
                Err(_) => break,
            }
            i += 1;
        }
        self.value_of(&state, seat)
    }

    fn value_of(&mut self, state: &GameState, seat: Seat) -> f64 {
        if state.is_game_over() {
            return if state.winner == Some(seat) { 1.0 } else { 0.0 };
        }
        let sense = self.judge.as_mut().unwrap_or(&mut self.sense);
        sense.input.read_state(state, state.active_player, true);
        sense.run.read_state(&sense.input);
        let lead = sense.run.lead_of(&sense.input);
        1.0 / (1.0 + exp(if state.active_player == seat { -lead } else { lead }))
    }
}

/// e to the power of `x`, as Dart works it out where this runs, because
/// libraries differ in the last digit and a decision can hang on it. On a PC
/// and a server that is the C library, which Rust uses as well. In a browser
/// Dart asks `Math.exp`, so the module asks whoever loads it for that.
#[cfg(not(target_arch = "wasm32"))]
fn exp(x: f64) -> f64 {
    x.exp()
}

#[cfg(target_arch = "wasm32")]
fn exp(x: f64) -> f64 {
    #[link(wasm_import_module = "env")]
    extern "C" {
        #[link_name = "exp"]
        fn host_exp(x: f64) -> f64;
    }
    // SAFETY: a function of numbers, which the loader has to give.
    unsafe { host_exp(x) }
}
