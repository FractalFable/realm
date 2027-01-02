# packages/corsair_vision

- **Purpose**: Reads decks from pictures: finds the cards in a picture and the text of a list, in plain Dart. Also reads orders and wants lists on Cardmarket (`MarketReader`).
- **Allowed deps**: `meta` (never Flutter, never `dart:io`).
- **Public API**: `lib/corsair_vision.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_vision`.
- **Invariants**: Nothing here knows a real card: how cards look comes from a file with prints (`CardPrints`), which is made from pictures and as private as they are, so never put one into this repository or a test. The networks in `*_layers.dart` have only seen text that [`tool/teach`](tool/teach/README.md) draws, so they may be public. A change of what `Printer` sees needs another `_format`, and new files from everyone who has pictures. What is not clear must never be marked as sure: a wrong card that a player does not look at is worse than ten questions. It runs as JavaScript too, where numbers of 32 bits are slow. The tests draw made-up cards, so measure a change of the finder also with real ones (`--cards` of the `preview` skill), and one of `LineFinder`, `LineReader`, or `MarketReader` with the tests in `test/orders_test.dart` of the private card folder.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
