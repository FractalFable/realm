import 'dart:io';

import 'recording.dart';

/// Plays matches with moves chosen at random and writes down every step, for
/// the engine in `rust/corsair_engine`, which has to reach the same state after
/// each one. See `rust/corsair_engine/PARITY.md`.
///
///     dart run tool/record_matches.dart --out matches.jsonl [--matches 20]
///         [--seed 1] [--catalog catalog.json --decks decks.json] [--log]
///         [--every-card] [--focus <card>,<card> [--with <card>,<card>]] [--head-starts] [--wrong] [--bot] [--plan <guesses> <moves> [--weights <file>]]
///         [--time] [--deck-checks <decks>]
///
/// `--catalog` is what `CardCatalog.toJson` writes and `--decks` a list of
/// what `DeckList.toJson` writes. Without them, the built-in cards play.
/// `--log` also compares the log of the match. `--time` writes no steps and
/// says how many the rules play in a second. `--deck-checks` also writes
/// that many decks, most of them with something wrong, and what the deck check
/// says about each.
void main(List<String> args) {
  final at = args.indexOf('--out');
  if (at < 0 || at + 1 >= args.length) {
    stderr.writeln(
      'Usage: record_matches.dart --out <file> [--matches <n>] '
      '[--seed <n>] [--catalog <file> --decks <file>] [--log]',
    );
    exit(64);
  }
  final sink = File(args[at + 1]).openSync(mode: .write);
  record(
    args,
    read: (path) => File(path).readAsStringSync(),
    write: sink.writeStringSync,
    say: stdout.writeln,
  );
  sink.closeSync();
}
