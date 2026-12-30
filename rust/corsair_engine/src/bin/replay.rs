//! Replays what `packages/corsair_core/tool/record_matches.dart` wrote, and
//! says where this engine differs from Dart. See `PARITY.md`.
//!
//!     replay <matches.jsonl> [--show <n>] [--coverage <file>]
//!
//! It never fails because of a difference: it reports them.

use std::collections::BTreeMap;
use std::io::{BufRead, BufReader};
use std::panic::{catch_unwind, AssertUnwindSafe};

use corsair_engine::ability::CardAbility;
use corsair_engine::action::Action;
use corsair_engine::planner::{Effort, Network, Planner};
use corsair_engine::bot::{distinct_moves, free_moves, NetworkInput, Places};
use corsair_engine::catalog::Catalog;
use corsair_engine::deck::{validate_deck, validate_free_deck, DeckIssue};
use corsair_engine::engine::{DeckList, Engine, SeatTerms};
use corsair_engine::ids::Seat;
use corsair_engine::json::*;
use corsair_engine::state::GameState;

/// Where two JSON values differ first, for a person to read.
fn difference(dart: &J, rust: &J, path: &str) -> Option<String> {
    match (dart, rust) {
        (J::Object(a), J::Object(b)) => {
            for (key, value) in a {
                match b.get(key) {
                    None => return Some(format!("{path}.{key}: missing in Rust, Dart has {}", short(value))),
                    Some(other) => {
                        if let Some(found) = difference(value, other, &format!("{path}.{key}")) {
                            return Some(found);
                        }
                    }
                }
            }
            b.iter().find(|(key, _)| !a.contains_key(*key)).map(|(key, value)| format!("{path}.{key}: only in Rust, {}", short(value)))
        }
        (J::Array(a), J::Array(b)) => {
            for (i, (x, y)) in a.iter().zip(b).enumerate() {
                if let Some(found) = difference(x, y, &format!("{path}[{i}]")) {
                    return Some(found);
                }
            }
            (a.len() != b.len()).then(|| format!("{path}: {} entries in Dart, {} in Rust", a.len(), b.len()))
        }
        _ => (dart != rust).then(|| format!("{path}: Dart {}, Rust {}", short(dart), short(rust))),
    }
}

fn short(value: &J) -> String {
    let text = value.to_string();
    if text.len() > 160 {
        format!("{}…", &text[..text.char_indices().take_while(|(i, _)| *i < 160).last().map_or(0, |(i, c)| i + c.len_utf8())])
    } else {
        text
    }
}

/// The same difference for any card of any match.
fn general(text: &str) -> String {
    let mut out = String::new();
    let mut digits = false;
    for c in text.chars() {
        if c.is_ascii_digit() {
            if !digits {
                out.push('#');
            }
            digits = true;
        } else {
            digits = false;
            out.push(c);
        }
    }
    out.chars().take(110).collect()
}

fn panic_text(panic: Box<dyn std::any::Any + Send>) -> String {
    panic.downcast_ref::<String>().cloned().or(panic.downcast_ref::<&str>().map(|text| text.to_string())).unwrap_or("panic".into())
}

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

thread_local! {
    /// The moves that were not allowed and came out as in Dart.
    static WRONG: std::cell::Cell<usize> = const { std::cell::Cell::new(0) };
    /// The steps at which the bot's network read the same as in Dart.
    static SHOWN: std::cell::Cell<usize> = const { std::cell::Cell::new(0) };
    /// The decisions that the bot that looks ahead made the same as in Dart.
    static PLANNED: std::cell::Cell<usize> = const { std::cell::Cell::new(0) };
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let path = args.get(1).expect("usage: replay <matches.jsonl> [--show <n>]");
    let show: usize = args.iter().position(|arg| arg == "--show").and_then(|at| args.get(at + 1)).map_or(3, |n| n.parse().unwrap());
    let file = BufReader::new(std::fs::File::open(path).expect("cannot open the file"));
    let mut lines = file.lines().map(|line| serde_json::from_str::<J>(&line.unwrap()).unwrap());
    let head = lines.next().expect("empty file");
    let head = obj(&head);
    let writes_log = opt_bool(head, "writesLog");
    let catalog_json = obj(&head["catalog"]);

    // Every ability must come back as the JSON that Dart wrote.
    let (mut abilities, mut wrong) = (0, 0);
    for pack in opt_list(catalog_json, "packs") {
        for card in opt_list(obj(pack), "cards") {
            for raw in opt_list(obj(card), "abilities") {
                abilities += 1;
                let back = CardAbility::from_json(obj(raw)).to_json();
                if &back != raw {
                    wrong += 1;
                    if wrong <= show {
                        println!("{}: ability differs\n  dart: {raw}\n  rust: {back}", req_str(obj(card), "id"));
                    }
                }
            }
        }
    }
    println!("abilities read and written back: {abilities}, different: {wrong}");

    let catalog = Catalog::from_json(catalog_json);
    let places = head.get("bot").map(|bot| {
        let bot = obj(bot);
        Places::new(&catalog, str_list(bot, "cards").collect::<Vec<_>>().into_iter(), req_int(bot, "first") as usize, req_int(bot, "second") as usize)
    });
    // The bot that looks ahead. Without networks of a file in each match, it
    // has the two that the recorder made, which know nothing.
    let effort = head.get("plan").map(|plan| Effort { guesses: req_int(obj(plan), "guesses") as usize, moves: req_int(obj(plan), "moves") as usize });
    let thinkers = head.get("plan").filter(|plan| has(obj(plan), "cards")).map(|plan| {
        let cards: Vec<&str> = str_list(obj(plan), "cards").collect();
        (Network::untrained(&catalog, cards.clone().into_iter(), 1, 16, 8), Network::untrained(&catalog, cards.into_iter(), 2, 16, 8))
    });
    let mut planner = thinkers.as_ref().map(|(network, judge)| std::cell::RefCell::new(Planner::new(&catalog, network, Some(judge), effort.unwrap())));
    let engine = Engine::new(&catalog, writes_log);
    std::panic::set_hook(Box::new(|_| {}));

    let (mut matches, mut whole, mut steps, mut same) = (0, 0, 0, 0);
    let mut reasons: BTreeMap<String, usize> = BTreeMap::new();
    let mut shown = 0;
    let mut state: Option<GameState> = None;
    let mut name = String::new();
    let mut step_of_match = 0;
    let note = |reasons: &mut BTreeMap<String, usize>, shown: &mut usize, name: &str, step: usize, why: String| {
        if *shown < show {
            *shown += 1;
            println!("{name} step {step}: {why}");
        }
        *reasons.entry(general(&why)).or_default() += 1;
    };
    let (mut decks_checked, mut decks_same, mut decks_refused) = (0, 0, 0);
    for line in lines {
        let line = obj(&line);
        if has(line, "deckCheck") {
            // A deck that Dart looked at: the same issues, in the same order
            // and words, and the same answer when a match starts with it.
            let deck = DeckList::from_json(obj(&line["deckCheck"]));
            let other = DeckList::from_json(obj(&line["against"]));
            let written = |issues: Vec<DeckIssue>| {
                J::Array(issues.into_iter().map(|issue| serde_json::json!({"code": issue.code, "message": issue.message, "cardId": issue.card})).collect())
            };
            let refused = |why: Option<String>| why.map_or(J::Null, J::String);
            let found = catch_unwind(AssertUnwindSafe(|| {
                serde_json::json!({
                    "issues": written(validate_deck(&deck, &catalog)),
                    "free": written(validate_free_deck(&deck, &catalog)),
                    "refused": [refused(engine.refused_deck([&deck, &other], false)), refused(engine.refused_deck([&other, &deck], true))],
                })
            }));
            decks_checked += 1;
            decks_refused += usize::from(!line["refused"][0].is_null());
            let dart = serde_json::json!({"issues": line["issues"], "free": line["free"], "refused": line["refused"]});
            match found {
                Ok(rust) if rust == dart => decks_same += 1,
                Ok(rust) => note(&mut reasons, &mut shown, "deck check", decks_checked, format!("deck {}\n  dart: {dart}\n  rust: {rust}", line["deckCheck"])),
                Err(panic) => note(&mut reasons, &mut shown, "deck check", decks_checked, panic_text(panic)),
            }
            continue;
        }
        if has(line, "match") {
            if state.is_some() {
                whole += 1;
            }
            matches += 1;
            step_of_match = 0;
            name = format!("match {} (seed {})", line["match"], line["seed"]);
            let decks = [DeckList::from_json(obj(&line["p1Deck"])), DeckList::from_json(obj(&line["p2Deck"]))];
            let seat_terms = |seat: &str| {
                let of = line.get("terms").and_then(|terms| terms.get(seat)).and_then(|of| of.as_object());
                let number = |key: &str| of.and_then(|of| of.get(key)).and_then(|n| n.as_i64()).unwrap_or(0);
                SeatTerms { extra_cards: number("extraCards"), extra_energy: number("extraEnergy"), more_energy: number("moreEnergy") }
            };
            let terms = [seat_terms("p1"), seat_terms("p2")];
            if let Some(networks) = line.get("networks") {
                // They stay for the rest of the run, which a comparison can
                // afford.
                let read = |json: &J| -> &'static Network {
                    let json = obj(json);
                    let cards: Vec<&str> = str_list(json, "cards").collect();
                    let places = Places::new(&catalog, cards.into_iter(), req_int(json, "first") as usize, req_int(json, "second") as usize);
                    let bytes = base64(req_str(json, "values"));
                    let values = bytes.chunks_exact(4).map(|four| f32::from_le_bytes([four[0], four[1], four[2], four[3]])).collect();
                    Box::leak(Box::new(Network::new(places, values)))
                };
                let moves = read(&networks["moves"]);
                let judge = networks.get("judge").map(read);
                planner = Some(std::cell::RefCell::new(Planner::new(&catalog, moves, judge, effort.unwrap())));
            }
            let made = catch_unwind(AssertUnwindSafe(|| {
                let free_decks = line.get("terms").and_then(|terms| terms.get("freeDecks")) == Some(&J::Bool(true));
                engine.start_match(&format!("m{}", line["match"]), [&decks[0], &decks[1]], req_int(line, "seed"), terms, free_decks)
            }));
            state = match made {
                Ok(Ok(made)) => match difference(&line["state"], &made.dump(&catalog, writes_log), "state") {
                    None => Some(made),
                    Some(why) => {
                        note(&mut reasons, &mut shown, &name, 0, why);
                        None
                    }
                },
                Ok(Err(error)) => {
                    note(&mut reasons, &mut shown, &name, 0, format!("refused: {}", error.message));
                    None
                }
                Err(panic) => {
                    note(&mut reasons, &mut shown, &name, 0, panic_text(panic));
                    None
                }
            };
            continue;
        }
        steps += 1;
        step_of_match += 1;
        let Some(before) = state.take() else { continue };
        let seat = Seat::from_name(req_str(line, "seat"));
        let action = Action::from_json(obj(&line["action"]));
        let done = catch_unwind(AssertUnwindSafe(|| {
            let offered = engine.legal_actions(&before, seat);
            let legal = J::Array(offered.iter().map(Action::to_json).collect());
            if let Some(why) = difference(&line["legal"], &legal, "legal") {
                return Err(why);
            }
            // What the bot's network reads, and the moves that it chooses
            // from.
            if let (Some(places), Some(dart)) = (&places, line.get("bot")) {
                let free = free_moves(offered, &before, &catalog);
                let moves = distinct_moves(&before, seat, &free, 0, &catalog);
                let mut input = NetworkInput::new(places, &catalog);
                input.read_state(&before, seat, false);
                input.read_moves(&before, seat, &moves, None);
                let mut rust = serde_json::json!({
                    "moves": moves.iter().map(Action::to_json).collect::<Vec<J>>(),
                    "rows": input.rows,
                    "dense": input.dense.to_vec(),
                    "moveStarts": input.move_starts,
                    "moveFeatures": input.move_features,
                    "moveAmounts": input.move_amounts,
                });
                input.read_state(&before, seat, true);
                rust["allRows"] = serde_json::json!(input.rows);
                rust["allDense"] = serde_json::json!(input.dense.to_vec());
                if let Some(why) = difference(dart, &rust, "bot") {
                    return Err(why);
                }
                SHOWN.with(|count| count.set(count.get() + 1));
            }
            // What the bot that looks ahead finds out about this decision.
            if let (Some(planner), Some(dart)) = (&planner, line.get("plan")) {
                let planned = planner.borrow_mut().decide(&before, seat);
                let rust = serde_json::json!({
                    "moves": planned.moves.iter().map(Action::to_json).collect::<Vec<J>>(),
                    "scores": planned.scores,
                    "chances": planned.chances,
                    "why": planned.why.name(),
                });
                if let Some(why) = difference(dart, &rust, "plan") {
                    return Err(why);
                }
                PLANNED.with(|count| count.set(count.get() + 1));
            }
            // What Dart refused, or took although it was not offered.
            for tried in opt_list(line, "wrong") {
                let tried = obj(tried);
                let by = Seat::from_name(req_str(tried, "seat"));
                let wrong = Action::from_json(obj(&tried["action"]));
                let dart = match tried.get("code") {
                    Some(code) => serde_json::json!({"code": code, "message": tried["message"]}),
                    None => tried["state"].clone(),
                };
                let rust = match engine.apply_action(&before, by, &wrong) {
                    Ok(next) => next.dump(&catalog, writes_log),
                    Err(error) => serde_json::json!({"code": error.code.name(), "message": error.message}),
                };
                if let Some(why) = difference(&dart, &rust, "wrong move") {
                    return Err(format!("{} by {}: {why}", wrong.to_json()["kind"], by.name()));
                }
                WRONG.with(|count| count.set(count.get() + 1));
            }
            match engine.apply_action(&before, seat, &action) {
                Ok(next) => match difference(&line["state"], &next.dump(&catalog, writes_log), "state") {
                    None => Ok(next),
                    Some(why) => Err(format!("after {}: {why}", action.to_json()["kind"])),
                },
                Err(error) => Err(format!("{} refused: {}", action.to_json()["kind"], error.message)),
            }
        }));
        match done {
            Ok(Ok(next)) => {
                same += 1;
                state = Some(next);
            }
            Ok(Err(why)) => note(&mut reasons, &mut shown, &name, step_of_match, why),
            Err(panic) => note(&mut reasons, &mut shown, &name, step_of_match, panic_text(panic)),
        }
    }
    if state.is_some() {
        whole += 1;
    }
    println!("matches the same to the end: {whole} of {matches}");
    if decks_checked > 0 {
        println!("decks that both check the same: {decks_same} of {decks_checked} ({decks_refused} of them may not be played)");
    }
    println!("steps the same before the first difference: {same} of {steps}");
    println!("moves that were not allowed and came out the same: {}", WRONG.with(|count| count.get()));
    if planner.is_some() {
        println!("decisions of the bot that looks ahead that were the same: {} of {steps}", PLANNED.with(|count| count.get()));
    }
    if places.is_some() {
        println!("steps at which the bot's network read the same: {} of {steps}", SHOWN.with(|count| count.get()));
    }

    // What of the cards these matches have reached in Rust. A step that
    // differs ends its match, so this counts only what was the same.
    let seen = corsair_engine::coverage::take();
    let mut all = 0;
    let mut missing: BTreeMap<String, Vec<String>> = BTreeMap::new();
    for card in &catalog.cards {
        for ability in &card.abilities {
            all += 1;
            if !seen.abilities.contains(&(card.id.to_string(), ability.id.to_string())) {
                missing.entry(ability.trigger.name().to_string()).or_default().push(format!("{} {}", card.id, ability.id));
            }
        }
    }
    let left: usize = missing.values().map(|ids| ids.len()).sum();
    println!("abilities of cards reached: {} of {all}", all - left);
    for (trigger, ids) in &missing {
        println!("  not reached, {trigger}: {}", ids.len());
    }
    println!("kinds of steps, costs and conditions reached: {}", seen.parts.len());
    if let Some(path) = args.iter().position(|arg| arg == "--coverage").and_then(|at| args.get(at + 1)) {
        let mut text = String::new();
        for (part, count) in &seen.parts {
            text += &format!("{count}\t{part}\n");
        }
        for (trigger, ids) in &missing {
            for id in ids {
                text += &format!("not reached\t{trigger}\t{id}\n");
            }
        }
        std::fs::write(path, text).expect("cannot write the coverage");
    }
    let mut reasons: Vec<_> = reasons.into_iter().collect();
    reasons.sort_by_key(|(_, count)| std::cmp::Reverse(*count));
    for (why, count) in reasons.iter().take(15) {
        println!("  {count} x {why}");
    }
}
