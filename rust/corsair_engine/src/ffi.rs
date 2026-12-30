//! The engine as a library that Dart calls: `dart:ffi` on Windows and on the
//! server, and WebAssembly in a browser. The same functions in each. Not in
//! use; `PARITY.md` says how the builds are checked.
//!
//! Everything goes over as JSON in UTF-8, as the Dart classes write it
//! (`CardCatalog.toJson` with `rules`, `DeckList.toJson`, `GameAction.toJson`).
//! The caller gets memory for what it sends from [`corsair_alloc`] and gives
//! it back with [`corsair_free`]. A function that answers returns a block that
//! starts with its length (4 bytes, little-endian) and goes back with
//! [`corsair_answer_free`]; an answer is `{"ok": ...}` or
//! `{"error": {"code": ..., "message": ...}}`.
//!
//! A catalog, its matches and its bots are not safe to use from two threads
//! at once: they belong to one isolate or one web worker.
//!
//! Without a panic handler that unwinds (WebAssembly), a mistake of the
//! caller, such as a card that the catalog does not know, stops the module.
//! Elsewhere it comes back as an error with the code `panic`.

use std::panic::{catch_unwind, AssertUnwindSafe};

use serde_json::json;

use crate::action::Action;
use crate::bot::Places;
use crate::catalog::Catalog;
use crate::engine::{DeckList, Engine, EngineResult, SeatTerms};
use crate::ids::Seat;
use crate::json::*;
use crate::planner::{Effort, Network, Planner};
use crate::state::GameState;

/// Raised when a function or an answer changes its meaning.
pub const ABI: u32 = 1;

/// A match with the catalog that it is played with.
pub struct Game {
    catalog: *const Catalog,
    state: GameState,
    writes_log: bool,
}

/// A bot that looks ahead, with its networks.
pub struct Bot {
    planner: Option<Planner<'static>>,
    moves: *mut Network,
    judge: *mut Network,
}

fn answer(json: J) -> *mut u8 {
    let text = json.to_string().into_bytes();
    let mut block = Vec::with_capacity(text.len() + 4);
    block.extend_from_slice(&(text.len() as u32).to_le_bytes());
    block.extend_from_slice(&text);
    Box::into_raw(block.into_boxed_slice()) as *mut u8
}

fn ok(value: J) -> J {
    json!({ "ok": value })
}

fn error(code: &str, message: &str) -> J {
    json!({ "error": { "code": code, "message": message } })
}

/// The answer of `work`, or its panic as an error.
fn guarded(work: impl FnOnce() -> J) -> *mut u8 {
    answer(catch_unwind(AssertUnwindSafe(work)).unwrap_or_else(|panic| {
        let text = panic.downcast_ref::<String>().cloned().or_else(|| panic.downcast_ref::<&str>().map(|text| text.to_string()));
        error("panic", text.as_deref().unwrap_or("The engine stopped."))
    }))
}

/// # Safety
/// `ptr` and `len` are a block that the caller owns for the call, or `ptr`
/// is null.
unsafe fn read(ptr: *const u8, len: usize) -> J {
    assert!(!ptr.is_null(), "The JSON is missing.");
    serde_json::from_slice(std::slice::from_raw_parts(ptr, len)).expect("JSON")
}

/// Panics with what is missing if `ptr` is null, so that it comes back as an
/// error and nothing reads from it.
fn present<T>(ptr: *const T, what: &str) -> *const T {
    assert!(!ptr.is_null(), "The {what} is missing.");
    ptr
}

/// Memory from [`corsair_alloc`] lies at a multiple of 8 bytes, so that the
/// caller can keep numbers and pointers in it.
fn layout(len: usize) -> Option<std::alloc::Layout> {
    std::alloc::Layout::from_size_align(len.max(1), 8).ok()
}

fn seat_of(seat: u32) -> Seat {
    if seat == 0 {
        Seat::P1
    } else {
        Seat::P2
    }
}

fn result_json(result: &EngineResult) -> J {
    match result {
        Ok(_) => ok(J::Null),
        Err(refused) => error(&refused.code.name(), &refused.message),
    }
}

#[no_mangle]
pub extern "C" fn corsair_abi() -> u32 {
    ABI
}

/// Memory for `len` bytes that the caller fills, all zero, at a multiple of
/// 8 bytes. Null if there is none.
#[no_mangle]
pub extern "C" fn corsair_alloc(len: usize) -> *mut u8 {
    match layout(len) {
        // SAFETY: the layout is never of size zero.
        Some(layout) => unsafe { std::alloc::alloc_zeroed(layout) },
        None => std::ptr::null_mut(),
    }
}

/// # Safety
/// `ptr` and `len` are from [`corsair_alloc`], not freed before, or `ptr` is
/// null.
#[no_mangle]
pub unsafe extern "C" fn corsair_free(ptr: *mut u8, len: usize) {
    if let (false, Some(layout)) = (ptr.is_null(), layout(len)) {
        std::alloc::dealloc(ptr, layout);
    }
}

/// # Safety
/// `ptr` is an answer of this library, not freed before, or null.
#[no_mangle]
pub unsafe extern "C" fn corsair_answer_free(ptr: *mut u8) {
    if ptr.is_null() {
        return;
    }
    let len = u32::from_le_bytes(*(ptr as *const [u8; 4])) as usize + 4;
    drop(Box::from_raw(std::ptr::slice_from_raw_parts_mut(ptr, len)));
}

/// The catalog of what `CardCatalog.toJson` wrote, with `rules`, or null if
/// it cannot be read.
///
/// # Safety
/// `json` and `len` are a block that the caller owns for the call.
#[no_mangle]
pub unsafe extern "C" fn corsair_catalog_new(json: *const u8, len: usize) -> *mut Catalog {
    catch_unwind(|| Box::into_raw(Box::new(Catalog::from_json(obj(&read(json, len)))))).unwrap_or(std::ptr::null_mut())
}

/// # Safety
/// `catalog` is from [`corsair_catalog_new`], and none of its matches and
/// bots is left; or it is null.
#[no_mangle]
pub unsafe extern "C" fn corsair_catalog_free(catalog: *mut Catalog) {
    if !catalog.is_null() {
        drop(Box::from_raw(catalog));
    }
}

/// A new match, as `GameEngine.createMatch` makes it, from
/// `{"matchId", "p1Deck", "p2Deck", "seed", "terms"?}`. Writes the match to
/// `game` and answers `null`, or answers why it is refused.
///
/// # Safety
/// `catalog` is from [`corsair_catalog_new`], `json` and `len` a block of
/// the caller, and `game` a place for one pointer.
#[no_mangle]
pub unsafe extern "C" fn corsair_match_new(catalog: *const Catalog, json: *const u8, len: usize, writes_log: u32, game: *mut *mut Game) -> *mut u8 {
    guarded(|| {
        let catalog = present(catalog, "catalog");
        present(game, "place for the match");
        let asked = read(json, len);
        let asked = obj(&asked);
        let decks = [DeckList::from_json(obj(&asked["p1Deck"])), DeckList::from_json(obj(&asked["p2Deck"]))];
        let terms = asked.get("terms").and_then(|terms| terms.as_object());
        let seat_terms = |seat: &str| {
            let of = terms.and_then(|terms| terms.get(seat)).and_then(|of| of.as_object());
            let number = |key: &str| of.and_then(|of| of.get(key)).and_then(|n| n.as_i64()).unwrap_or(0);
            SeatTerms { extra_cards: number("extraCards"), extra_energy: number("extraEnergy"), more_energy: number("moreEnergy") }
        };
        let free_decks = terms.is_some_and(|terms| opt_bool(terms, "freeDecks"));
        let engine = Engine::new(&*catalog, writes_log != 0);
        let made = engine.start_match(req_str(asked, "matchId"), [&decks[0], &decks[1]], req_int(asked, "seed"), [seat_terms("p1"), seat_terms("p2")], free_decks);
        let answer = result_json(&made);
        if let Ok(state) = made {
            *game = Box::into_raw(Box::new(Game { catalog, state, writes_log: writes_log != 0 }));
        }
        answer
    })
}

/// # Safety
/// `game` is a match of this library, not freed before, or null.
#[no_mangle]
pub unsafe extern "C" fn corsair_match_free(game: *mut Game) {
    if !game.is_null() {
        drop(Box::from_raw(game));
    }
}

/// The same match once more, to try something on. Null for null.
///
/// # Safety
/// `game` is a match of this library, or null.
#[no_mangle]
pub unsafe extern "C" fn corsair_match_copy(game: *const Game) -> *mut Game {
    if game.is_null() {
        return std::ptr::null_mut();
    }
    let game = &*game;
    Box::into_raw(Box::new(Game { catalog: game.catalog, state: game.state.clone(), writes_log: game.writes_log }))
}

/// Does `GameEngine.applyAction` with the action `json` of the seat `seat`
/// (0 or 1). Answers `null`, or why the move is refused; then the match is
/// as before.
///
/// # Safety
/// `game` is a match of this library, `json` and `len` a block of the caller.
#[no_mangle]
pub unsafe extern "C" fn corsair_match_apply(game: *mut Game, seat: u32, json: *const u8, len: usize) -> *mut u8 {
    guarded(|| {
        let game = &mut *(present(game, "match") as *mut Game);
        let action = Action::from_json(obj(&read(json, len)));
        let result = Engine::new(&*game.catalog, game.writes_log).apply_action(&game.state, seat_of(seat), &action);
        let answer = result_json(&result);
        if let Ok(next) = result {
            game.state = next;
        }
        answer
    })
}

/// What `GameEngine.legalActions` offers the seat `seat`, as a list.
///
/// # Safety
/// `game` is a match of this library.
#[no_mangle]
pub unsafe extern "C" fn corsair_match_legal(game: *const Game, seat: u32) -> *mut u8 {
    guarded(|| {
        let game = &*present(game, "match");
        let offered = Engine::new(&*game.catalog, game.writes_log).legal_actions(&game.state, seat_of(seat));
        ok(J::Array(offered.iter().map(Action::to_json).collect()))
    })
}

/// The whole match, as the comparison with Dart reads it
/// (`GameState::dump`), with its log if it writes one.
///
/// # Safety
/// `game` is a match of this library.
#[no_mangle]
pub unsafe extern "C" fn corsair_match_state(game: *const Game) -> *mut u8 {
    guarded(|| {
        let game = &*present(game, "match");
        ok(game.state.dump(&*game.catalog, game.writes_log))
    })
}

/// A bot that looks ahead (`PlanningBot` for a free bot), from
/// `{"moves": {"cards", "first", "second"}, "judge"?: {...}, "guesses",
/// "depth"}` and the numbers of its networks as `BotNetwork.forCards` has
/// them for the cards of a match. Null if it cannot be made.
///
/// # Safety
/// `catalog` is from [`corsair_catalog_new`], `json` and `len` a block of the
/// caller, and `moves` and `judge` hold `moves_len` and `judge_len` numbers.
#[no_mangle]
pub unsafe extern "C" fn corsair_bot_new(
    catalog: *const Catalog,
    json: *const u8,
    len: usize,
    moves: *const f32,
    moves_len: usize,
    judge: *const f32,
    judge_len: usize,
) -> *mut Bot {
    catch_unwind(|| {
        let catalog: &'static Catalog = &*present(catalog, "catalog");
        let asked = read(json, len);
        let asked = obj(&asked);
        let network = |json: &Obj, values: *const f32, count: usize| {
            let cards: Vec<&str> = str_list(json, "cards").collect();
            let places = Places::new(catalog, cards.into_iter(), req_int(json, "first") as usize, req_int(json, "second") as usize);
            // Copied one by one: the caller's numbers need not lie at a
            // multiple of four bytes.
            let values = present(values, "numbers of a network");
            Box::new(Network::new(places, (0..count).map(|i| values.add(i).read_unaligned()).collect()))
        };
        // Boxes until nothing can go wrong any more, so that a panic gives
        // them back.
        let moves = network(obj(&asked["moves"]), moves, moves_len);
        let judge = asked.get("judge").filter(|judge| !judge.is_null()).map(|json| network(obj(json), judge, judge_len));
        let effort = Effort { guesses: req_int(asked, "guesses") as usize, moves: req_int(asked, "depth") as usize };
        // The planner reads the networks for as long as the bot lives, and
        // the bot gives them back after it ([`corsair_bot_free`]). A box does
        // not move what it holds.
        let moves_there: &'static Network = &*(&*moves as *const Network);
        let judge_there: Option<&'static Network> = judge.as_deref().map(|judge| &*(judge as *const Network));
        let planner = Planner::new(catalog, moves_there, judge_there, effort);
        Box::into_raw(Box::new(Bot { planner: Some(planner), moves: Box::into_raw(moves), judge: judge.map_or(std::ptr::null_mut(), Box::into_raw) }))
    })
    .unwrap_or(std::ptr::null_mut())
}

/// # Safety
/// `bot` is from [`corsair_bot_new`], not freed before, or null.
#[no_mangle]
pub unsafe extern "C" fn corsair_bot_free(bot: *mut Bot) {
    if bot.is_null() {
        return;
    }
    let mut bot = Box::from_raw(bot);
    bot.planner = None;
    drop(Box::from_raw(bot.moves));
    if !bot.judge.is_null() {
        drop(Box::from_raw(bot.judge));
    }
}

/// What the bot decides for the seat `seat`: `{"moves", "scores",
/// "chances"}`, the best move first, as `PlanningBot.decide`.
///
/// # Safety
/// `bot` and `game` are of this library and of the same catalog.
#[no_mangle]
pub unsafe extern "C" fn corsair_bot_decide(bot: *mut Bot, game: *const Game, seat: u32) -> *mut u8 {
    guarded(|| {
        let bot = &mut *(present(bot, "bot") as *mut Bot);
        let game = &*present(game, "match");
        let planned = bot.planner.as_mut().expect("a bot").decide(&game.state, seat_of(seat));
        ok(json!({
            "moves": planned.moves.iter().map(Action::to_json).collect::<Vec<_>>(),
            "scores": planned.scores,
            "chances": planned.chances,
        }))
    })
}
