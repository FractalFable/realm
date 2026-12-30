# The Rust engine and how it is kept the same as Dart

`rust/corsair_engine` is the rules of Corsair in Rust: every card, cost,
condition, trigger and prompt of `packages/corsair_core`, and what a bot's
network reads of a match (`src/bot.rs`). **It is not in use.**
The app, the server and the simulations run the Dart engine, and the Dart
engine says what is right. Nothing switches over, and no Dart is removed,
before the owner has seen the proof and said so.

## Who changes what

- **A change of the rules, of the cards, or of what the bot's network reads
  is made in Dart only**, as before (`new-effect` skill). Nobody has to port
  it to Rust in the same PR.
- After each merge to `develop` that touches the engine, the workflow
  `parity` compares both and writes what differs into its summary. It runs
  after the merge and is not a required check, so it never holds a PR and
  adds nothing to `check`.
- `Corsair parity: DIFFERENT` therefore means that the Rust engine is behind,
  not that a PR is wrong. The thread that owns the Rust engine reads the
  report and ports what is missing.

## How they are compared

```bash
./scripts/corsair_parity.sh                         # 300 matches, built-in cards
./scripts/corsair_parity.sh --every-card            # decks made of every card
./scripts/corsair_parity.sh --matches 12000 --seed 23 \
    --catalog cards.json --every-card               # a pack's cards
./scripts/corsair_parity.sh --catalog cards.json \
    --focus EX01-021 --with EX01-027 --head-starts  # around one card
./scripts/corsair_parity.sh --every-card --bot      # also what the bot reads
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
- The one that is left cannot happen in Dart either: the card would trash
  itself to stay in play, and `costs.dart` refuses that ("A card cannot be
  trashed to keep itself in play").
- A rule changed on purpose in Rust was reported at once, with its place.

With `--bot`, what the network reads was the same at every step of 19,800
matches: 3,230,777 steps, of 2,300 matches with the real decks and 17,500
with decks of every card (seeds 61 to 97), part of them with head starts.

## Speed

`src/bin/bench.rs` plays recorded matches again without comparing, and
`record_matches.dart --time` plays the same ones in Dart: the offered moves
of each step, then the move. On 300 matches with the real decks (58,204
steps, one core): Rust about 265,000 steps a second, Dart compiled with
`dart compile exe` 83,000, Dart with `dart run` 57,000.

## Not done

- **The match log** (`engine/log.dart`, `match_log_writer.dart`) is not
  ported. `// log: <type>` marks each place, and `apply_action` refuses to
  run with `writes_log`. Simulations play without the log; the app and the
  server need it.
- **The check of decks** (`validateDeck`, `validateFreeDeck`) is not ported:
  `create_match` takes any deck. Simulations play decks that Dart has checked.
- **The bot that looks ahead** (`PlanningBot.chooseAction`, its search and
  its weights) and the network's own arithmetic. `src/bot.rs` has what a
  training needs: the moves to choose from and what the network reads.
- Builds for Windows, the server and the browser.
