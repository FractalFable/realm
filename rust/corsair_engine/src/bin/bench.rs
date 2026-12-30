//! Plays recorded matches again without comparing anything, to measure how
//! many steps the rules play in a second. `record_matches.dart --time`
//! measures the same in Dart: the legal moves of each step, then the move.
//!
//!     bench <matches.jsonl> [--rounds 3]

use std::io::{BufRead, BufReader};
use std::time::Instant;

use corsair_engine::action::Action;
use corsair_engine::catalog::Catalog;
use corsair_engine::engine::{DeckList, Engine, SeatTerms};
use corsair_engine::bot::Places;
use corsair_engine::json::{has, obj, req_int, req_str, str_list, J};
use corsair_engine::planner::{Effort, Network, Planner};
use corsair_engine::ids::Seat;

/// The bytes that Dart's `base64Encode` wrote.
fn base64(text: &str) -> Vec<u8> {
    let mut out = Vec::with_capacity(text.len() / 4 * 3);
    let (mut bits, mut count) = (0u32, 0);
    for byte in text.bytes() {
        let six = match byte {
            b'A'..=b'Z' => byte - b'A',
            b'a'..=b'z' => byte - b'a' + 26,
            b'0'..=b'9' => byte - b'0' + 52,
            b'+' => 62,
            b'/' => 63,
            _ => continue,
        };
        bits = bits << 6 | six as u32;
        count += 6;
        if count >= 8 {
            count -= 8;
            out.push((bits >> count) as u8);
        }
    }
    out
}

struct Recorded {
    /// The networks of the bot that looks ahead, if the file has them.
    networks: Option<(Network, Option<Network>)>,
    id: String,
    decks: [DeckList; 2],
    seed: i64,
    moves: Vec<(Seat, Action)>,
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let path = args.get(1).expect("usage: bench <matches.jsonl> [--rounds <n>]");
    let rounds: usize = args.iter().position(|arg| arg == "--rounds").and_then(|at| args.get(at + 1)).map_or(3, |n| n.parse().unwrap());
    let file = BufReader::new(std::fs::File::open(path).expect("cannot open the file"));
    let mut lines = file.lines().map(|line| serde_json::from_str::<J>(&line.unwrap()).unwrap());
    let head = lines.next().expect("empty file");
    let catalog = Catalog::from_json(obj(&obj(&head)["catalog"]));
    let engine = Engine::new(&catalog, false);
    let effort = head.get("plan").map(|plan| Effort { guesses: req_int(obj(plan), "guesses") as usize, moves: req_int(obj(plan), "moves") as usize });
    let mut matches: Vec<Recorded> = Vec::new();
    for line in lines {
        let line = obj(&line);
        if has(line, "match") {
            let read = |json: &J| {
                let json = obj(json);
                let places = Places::new(&catalog, str_list(json, "cards").collect::<Vec<_>>().into_iter(), req_int(json, "first") as usize, req_int(json, "second") as usize);
                let values = base64(req_str(json, "values")).chunks_exact(4).map(|four| f32::from_le_bytes([four[0], four[1], four[2], four[3]])).collect();
                Network::new(places, values)
            };
            matches.push(Recorded {
                networks: line.get("networks").map(|networks| (read(&networks["moves"]), networks.get("judge").map(read))),
                id: format!("m{}", line["match"]),
                decks: [DeckList::from_json(obj(&line["p1Deck"])), DeckList::from_json(obj(&line["p2Deck"]))],
                seed: req_int(line, "seed"),
                moves: Vec::new(),
            });
        } else {
            let made = (Seat::from_name(req_str(line, "seat")), Action::from_json(obj(&line["action"])));
            matches.last_mut().expect("a step before its match").moves.push(made);
        }
    }
    // With networks: how long the bot that looks ahead takes for the same
    // decisions, in place of the rules alone.
    if matches.iter().any(|recorded| recorded.networks.is_some()) {
        for round in 1..=rounds {
            let (mut steps, mut seconds) = (0usize, 0f64);
            for recorded in &matches {
                let Some((network, judge)) = &recorded.networks else { continue };
                let mut planner = Planner::new(&catalog, network, judge.as_ref(), effort.expect("the effort of the bot"));
                let Ok(mut state) = engine.create_match(&recorded.id, [&recorded.decks[0], &recorded.decks[1]], recorded.seed, [SeatTerms::default(); 2]) else { panic!("{} was refused", recorded.id) };
                for (seat, action) in &recorded.moves {
                    let start = Instant::now();
                    let chosen = planner.choose_action(&state, *seat);
                    seconds += start.elapsed().as_secs_f64();
                    assert!(chosen == *action, "{}: another move than in Dart", recorded.id);
                    state = engine.apply_action(&state, *seat, action).unwrap_or_else(|error| panic!("{} refused: {}", recorded.id, error.message));
                    steps += 1;
                }
            }
            println!("round {round}: the bot thought for {seconds:.2} s, {:.1} decisions a second", steps as f64 / seconds);
        }
        return;
    }
    for round in 1..=rounds {
        let start = Instant::now();
        let (mut steps, mut legal) = (0usize, 0usize);
        for recorded in &matches {
            let Ok(mut state) = engine.create_match(&recorded.id, [&recorded.decks[0], &recorded.decks[1]], recorded.seed, [SeatTerms::default(); 2]) else {
                panic!("{} was refused", recorded.id)
            };
            for (seat, action) in &recorded.moves {
                legal += engine.legal_actions(&state, *seat).len();
                state = match engine.apply_action(&state, *seat, action) {
                    Ok(next) => next,
                    Err(error) => panic!("{} refused: {}", recorded.id, error.message),
                };
                steps += 1;
            }
        }
        let seconds = start.elapsed().as_secs_f64();
        println!("round {round}: {} matches, {steps} steps, {legal} legal moves: {seconds:.2} s, {:.0} steps a second", matches.len(), steps as f64 / seconds);
    }
}
