# The Rust engine and how it is kept the same as Dart

`rust/corsair_engine` is the rules of Corsair in Rust: every card, cost,
condition, trigger and prompt of `packages/corsair_core`, what a bot's
network reads of a match (`src/bot.rs`), the look-ahead of a free bot
(`src/planner.rs`), the check of decks (`src/deck.rs`), and the log of a
match (`src/engine/log.rs`). **It is not in use.**
The app, the server and the simulations run the Dart engine, and the Dart
engine says what is right. Nothing switches over, and no Dart is removed,
before the owner has seen the proof and said so.

## Who changes what

- **A change of the rules, of the cards, of what the bot's network reads, or
  of how the bot looks ahead is made in Dart only**, as before (`new-effect` skill). Nobody has to port
  it to Rust in the same PR.
- After each merge to `develop` that touches the engine, the workflow
  `parity` compares both and writes what differs into its summary. It runs
  after the merge and is not a required check, so it never holds a PR and
  adds nothing to `check`.
- `Corsair parity: DIFFERENT` therefore means that the Rust engine is behind,
  not that a PR is wrong. The thread that owns the Rust engine reads the
  report and ports what is missing.

- The spot on which a Character lies (`PlayerBoardState.characterSpots` and
  `PlayCardAction.spot`) is only for the eye, and no rule goes by it. So
  `dumpState` leaves it out, and Rust does not have it. The same is true of
  the question for it after an effect (`GameState.unplaced`,
  `ChooseOptionPrompt.spots`), which only `GameState.choosers` get, and only with
  `GameState.choosersPlace`. Before Rust
  runs a match that somebody sees, it needs both.

## How they are compared

```bash
./scripts/corsair_parity.sh                         # 300 matches, built-in cards
./scripts/corsair_parity.sh --every-card            # decks made of every card
./scripts/corsair_parity.sh --matches 12000 --seed 23 \
    --catalog cards.json --every-card               # a pack's cards
./scripts/corsair_parity.sh --catalog cards.json \
    --focus EX01-021 --with EX01-027 --head-starts  # around one card
./scripts/corsair_parity.sh --every-card --bot      # also what the bot reads
./scripts/corsair_parity.sh --matches 40 --plan 3 8 # the bot that looks ahead
```

1. `packages/corsair_core/tool/record_matches.dart` plays matches with moves
   chosen at random and writes down, for every step: who moves, every move the
   rules offer, the move taken, and the whole state after it (`dumpState`,
   which also holds what `toJson` hides from the players). With `--wrong` it
   also tries moves that are not allowed and writes down the refusal.
2. `src/bin/replay.rs` makes the same match from the same seed and decks,
   and at every step compares the offered moves, the refusals with their
   reason, and the state. The first difference ends that match and is printed
   with its place, for example `state.p1.hand[2].cardId`.
3. It also reads every ability of the catalog and writes it back, which has to
   give the JSON it came from, and counts which abilities and which kinds of
   steps, costs and conditions the matches reached (`--coverage <file>` lists
   the ones they did not).

4. With `--bot`, the recorder also writes down at every step what a training
   bot is shown, and takes its move from the moves that such a bot chooses
   from: `PlanningBot.freeMoves` and `distinctMoves`, the rows and numbers of
   `NetworkInput.readState` as the player sees it and with all cards, and the
   moves as `readMoves` describes them. `src/bot.rs` has to give the same
   lists, number for number. A difference there ends the match like any
   other, and such a run never plays a move that a training bot leaves out
   (to concede, or the same move with a copy of a card), so the workflow
   keeps it as a run of its own beside the two for the rules.

5. With `--plan <guesses> <moves>`, `PlanningBot.decide` chooses every move,
   with two networks that know nothing, or with the bot of `--weights <file>`
   (`PlanningWeights.toJson`, which has to be free). The recorder writes down
   the moves that it compared, their scores and their chances to win, and
   `src/planner.rs` has to find the same ones, in the same order, to the last
   bit. With a file, the networks are written into each match as
   `BotNetwork.forCards` makes them for its cards.

6. With `--deck-checks <decks>`, the recorder also writes that many decks,
   most with something wrong (another Leader, a card that is not known,
   too many copies, too few cards, a count of zero), and what `validateDeck`,
   `validateFreeDeck` and `createMatch` say about each. `src/deck.rs` has to
   find the same issues, in the same order and words. `Engine::start_match`
   checks the decks as `createMatch` does, and the replay starts every
   match with it.

7. With `--log`, both engines write the log of the match, and it is part of
   the state that is compared: every entry with its words, who may read it,
   and the cards that it names. `src/engine/log.rs` finds what changed by
   comparing the match with its mark, as `match_log_writer.dart` does. Dart
   asks there whether a list is the very same object as before; Rust asks
   whether it holds the same. The head of `src/engine/log.rs` lists the
   three rare cases in which that can say something else; none came up.

`--every-card` builds each deck around the next Leader from the next cards of
the catalog, the cards that name that Leader or its traits, and cards that
share a trait with it, so that conditions such as "your Leader is ..." come
true. `--catalog` takes what `CardCatalog.toJson` writes, with `rules`.

The replay is built with the feature `coverage`. With it, the engine also
works out the continuous effects again each time it uses the ones it kept
(`GameState::continuous`) and stops if they differ, so a replay proves as well
that nothing kept between steps was out of date.

## What has been compared

With the 3,004 cards and 31 decks of the owner's pack, on 2026-12-30:

| Matches | Steps | The same |
| :--- | :--- | :--- |
| 630 with the real decks | 123,940 | all |
| 20,400 with decks of every card (seeds 5, 11, 23) | 3,158,169 | all |
| 2,560 with moves that are not allowed | 404,643 | all |
| 20,200 with decks built around the rarest cards, with head starts (seeds 41, 43, 47, 53) | 3,166,384 | all |

- 3,710,102 moves that are not allowed were refused in both, with the same
  code and message.
- 3,684 of 3,685 abilities were reached, and 85 kinds of steps, costs and
  conditions. Random play left 43 out. `--focus` reached all but one: it
  builds one deck with many copies of a card, the cards that it names
  (`--with` adds more), under a Leader that it asks for, against a deck that
  removes cards.
- The one that was left then could not happen in Dart either: the card would
  trash itself to stay in play, and Dart refused that. Since then a card can
  pay with itself, and one use of an ability saves all cards that leave
  together. Rust has both: 5,600 matches were the same afterwards, 1,500 of
  them built around the cards of the owner's pack with such an ability.
- A match under rules without a choice of who goes first started one count
  of `sequence` behind Dart. No pack in use has such rules. Fixed, and 500
  matches of the owner's pack with that rule turned off were the same.
- A rule changed on purpose in Rust was reported at once, with its place.

With `--bot`, what the network reads was the same at every step of 19,800
matches: 3,230,777 steps, of 2,300 matches with the real decks and 17,500
with decks of every card (seeds 61 to 97), part of them with head starts.

With `--plan`, the bot that looks ahead made the same decision with the same
scores each time: 187,301 decisions in 1,500 matches with networks that know
nothing (real decks with 3 guesses of 8 moves and 7 of 5, decks of every card
with head starts with 2 of 4), and 63,320 decisions in 280 matches with the
trained bot of the owner's pack on the real decks, with 3, 6 and 18 guesses
of 8 moves.

With `--log`, the log was the same word for word at 2,130,687 steps of
13,300 matches: with the real decks, with decks of every card, with head
starts, and with moves that are not allowed. 43 of the 45 kinds of entries
came up. The two that did not are for abilities that would start each other
forever, and for a change of Energy that fits no other sentence.

The check of decks said the same about 140,000 of 140,000 decks: 20,000 of
the built-in cards, 60,000 of the owner's pack, and 60,000 of that pack with
a list of banned and restricted cards put in, since the pack has none. Each
issue that a deck without a format can have came up, at least 2,000 times.

## The library

`src/ffi.rs` (feature `ffi`) is the engine as a library with a C interface:
the cards, a match, its offered moves, a move, a copy, and the bot that looks
ahead. Texts are JSON. The same code builds as `.so` for a server on Linux,
as `.dll` for Windows, and as WebAssembly for the browser.

`./scripts/corsair_builds.sh native` and `web` build it and check it through
that interface against matches that Dart recorded on the same machine:
`tool/native_check.dart` loads the library with `dart:ffi`, and
`web/check.mjs` loads the WebAssembly under Node. The `builds` jobs of the
`parity` workflow do that after a merge on Linux, on Windows and for the web.

Dart's own bot differs between a PC and a browser: `exp` has another last
digit in JavaScript than in the Dart VM, and the bot's chances are made of
it. So a decision can differ between the two in Dart itself. Rust follows
each: the native library uses the `exp` of the machine, and the WebAssembly
asks its host for `Math.exp`. For the web, the matches are therefore recorded
by Dart compiled to JavaScript (`tool/record_matches_js.dart`,
`web/record.mjs`).

On Linux and as WebAssembly: 5,773 of 5,773 steps and 17,737 moves beside the
real ones were the same through the library, and 1,670 of 1,670 decisions of
the trained bot of the owner's pack, each against its own recording.

## Speed

`src/bin/bench.rs` plays recorded matches again without comparing, and
`record_matches.dart --time` plays the same ones in Dart: the offered moves
of each step, then the move. On 300 matches with the real decks (58,204
steps, one core): Rust about 265,000 steps a second, Dart compiled with
`dart compile exe` 83,000, Dart with `dart run` 57,000.

The bot that looks ahead, on the same 2,586 decisions of 12 matches with the
trained bot and the real decks (3 guesses of 8 moves, one core): Rust about
810 decisions a second, Dart compiled with `dart compile exe` about 290.
`bench` measures that for a file with `--plan` and `--weights`, and the
recorder prints its own time.

## Not done

- **Formats** in the check of decks (`validateDeck(format: ...)`): a match
  asks for none, the screens that build decks do.
- **Bots that are not free, and styles.** `src/planner.rs` is
  `PlanningBot.decide` for a free network (`PlanningWeights.isFree`) with
  `BotStyle.balanced`, which is what the training makes. The rules of the
  simple bot (`SoloBot`, which other bots lean on), `BotStyle.aggressive` and
  `careful`, and bots without a network are not ported.
- **Reading a bot from JSON, and `BotNetwork.forCards`.** The networks come
  ready for the cards of a match.
- **Anything that loads the library.** No app and no server does. Before one
  hands a state or a move from outside to Rust: `GameState` cannot be read
  from JSON yet (a match starts in Rust and stays there), and
  `GameEngine.replayAction` is not ported. A move from outside is read as
  Dart reads it: `Action::from_json` reads none where `GameAction.fromJson`
  throws, and a text that names no card (`zzz`, `p1_007`) is `Iid::UNKNOWN`,
  which no match has, so the rules refuse the move as in Dart. With `--wrong`
  the recorder also tries each move with one card changed to such a text or
  to a card of an earlier move.
