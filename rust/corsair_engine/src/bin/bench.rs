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
use corsair_engine::json::{has, obj, req_int, req_str, J};
use corsair_engine::ids::Seat;

struct Recorded {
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
    let mut matches: Vec<Recorded> = Vec::new();
    for line in lines {
        let line = obj(&line);
        if has(line, "match") {
            matches.push(Recorded {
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
