# The Rust engine and how it is kept the same as Dart

`rust/corsair_engine` is the rules of Corsair in Rust: every card, cost,
condition, trigger and prompt of `packages/corsair_core`, what a bot's
network reads of a match (`src/bot.rs`), and the check of decks
(`src/deck.rs`). **Only the training of bots uses it**, for its millions of
quick matches. The app, the server and the simulations run the Dart engine,
and the Dart engine says what is right.

It has only what that training needs. The log of a match, the bot that looks
ahead, and the engine as a library for an app, a server or a browser were here
until January 2027 and compared the same as Dart too. If the game should ever
run on Rust, they are in Git, last in commit `c3861f3e`.

## Who changes what

- **A change of the rules, of the cards, or of what the bot's network reads is
  made in Dart only** (`new-effect` skill). Nobody has to port it to Rust in
  the same PR.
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
  `GameState.choosersPlace` and, for when it comes, `placesAtOnce`. Before Rust
  runs a match that somebody sees, it needs both.
- A person can take all cards of a search with one answer
  (`SelectRevealedCardsAction`), and bots take them one after the other. So
  Rust has only the single answers, and `dumpState` leaves out what the prompt
  tells the screen for it (`takesSeveral`, `differentNames`, `room`, `toLife`).

- The question for the order of the cards after a search
  (`GameState.choosersOrder`) is also only for `GameState.choosers`. Bots and
  recorded matches never get it, so Rust does not have it.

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

5. With `--deck-checks <decks>`, the recorder also writes that many decks,
   most with something wrong (another Leader, a card that is not known,
   too many copies, too few cards, a count of zero), and what `validateDeck`,
   `validateFreeDeck` and `createMatch` say about each. `src/deck.rs` has to
   find the same issues, in the same order and words. `Engine::start_match`
   checks the decks as `createMatch` does, and the replay starts every
   match with it.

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
- On 2027-01-01, 1,600 matches with the real cards and 1,000 around the cards
  that ask for power were the same. Before that, 3 of 300 with the real decks
  were not: Rust lacked the steps in which continuous abilities count
  (`ContinuousStep`), and the built-in cards never show that. So **compare with
  `--catalog` after a change of the rules**, and not only with the built-in
  cards.
- Later that day, 1,500 matches around the cards that ask for lost Life
  (`lifeLost`) or for a search that took nothing (`ifNone`), and 1,800 with
  decks of every card, 1,500 of them with `--bot`, were the same.
- On 2027-01-02, after an effect that plays from the trash could make room on a
  full field, 900 matches with the built-in cards and 600 with the owner's pack,
  900 of both with `--bot`, were the same.

With `--bot`, what the network reads was the same at every step of 19,800
matches: 3,230,777 steps, of 2,300 matches with the real decks and 17,500
with decks of every card (seeds 61 to 97), part of them with head starts.

The check of decks said the same about 140,000 of 140,000 decks: 20,000 of
the built-in cards, 60,000 of the owner's pack, and 60,000 of that pack with
a list of banned and restricted cards put in, since the pack has none. Each
issue that a deck without a format can have came up, at least 2,000 times.

## Speed

`src/bin/bench.rs` plays recorded matches again without comparing, and
`record_matches.dart --time` plays the same ones in Dart: the offered moves
of each step, then the move. On 300 matches with the real decks (58,204
steps, one core): Rust about 265,000 steps a second, Dart compiled with
`dart compile exe` 83,000, Dart with `dart run` 57,000.

## Not done

- **Formats** in the check of decks (`validateDeck(format: ...)`): a match
  asks for none, the screens that build decks do.
- **A match from outside.** `GameState` cannot be read from JSON (a match
  starts in Rust and stays there), and `GameEngine.replayAction` is not
  ported.
