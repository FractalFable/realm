#!/usr/bin/env bash
# Builds the Rust engine of Corsair (rust/corsair_engine, not in use) as the
# library that an app or a server would load, and checks that it gives the same
# as Dart through that door: the states, the offered moves, the moves that are
# refused, and what the bot that looks ahead decides.
# See rust/corsair_engine/PARITY.md.
#
#   ./scripts/corsair_builds.sh native [--strict]   .so on Linux, .dll on Windows
#   ./scripts/corsair_builds.sh web [--strict]      WebAssembly, under Node
#
# The matches are recorded on the same machine, by Dart as it runs there: for
# `web` by Dart compiled to JavaScript, because Dart's own numbers differ in
# the last digit between a PC and a browser, and Rust follows each. It only
# reports: the exit code is 0 also when they differ, unless `--strict`.
set -euo pipefail
cd "$(dirname "$0")/.."

kind="${1:-}" strict=false
[[ "${2:-}" == --strict ]] && strict=true
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
crate=rust/corsair_engine

differs() {
  echo "Corsair builds ($kind): DIFFERENT. $1"
  [[ -z "${GITHUB_ACTIONS:-}" ]] || echo "::warning title=Corsair builds ($kind)::$1"
  $strict && exit 1
  exit 0
}

# Two recordings: many matches with moves that are not allowed and the log,
# and a few in which the bot that looks ahead chooses the moves.
runs=("--matches 40 --seed 6 --wrong --log" "--matches 8 --seed 7 --plan 2 4 --networks")

case "$kind" in
  native)
    cargo build --quiet --release --features ffi --manifest-path "$crate/Cargo.toml" \
      || differs "The library does not build."
    case "$(uname -s)" in
      MINGW* | MSYS* | CYGWIN*) library="$crate/target/release/corsair_engine.dll" ;;
      Darwin) library="$crate/target/release/libcorsair_engine.dylib" ;;
      *) library="$crate/target/release/libcorsair_engine.so" ;;
    esac
    library="$(cd "$(dirname "$library")" && pwd)/$(basename "$library")"
    cd packages/corsair_core
    for run in "${runs[@]}"; do
      # shellcheck disable=SC2086
      dart run tool/record_matches.dart --out "$work/matches.jsonl" $run > "$work/recorder.txt" 2>&1 \
        || { tail -n 20 "$work/recorder.txt"; differs "Dart could not record ($run)."; }
      dart run tool/native_check.dart "$library" "$work/matches.jsonl" \
        || differs "The library differs from Dart ($run)."
    done
    ;;
  web)
    cargo build --quiet --release --features ffi --target wasm32-unknown-unknown \
      --manifest-path "$crate/Cargo.toml" || differs "The WebAssembly does not build."
    wasm="$PWD/$crate/target/wasm32-unknown-unknown/release/corsair_engine.wasm"
    web="$PWD/$crate/web"
    cd packages/corsair_core
    dart compile js -O2 -o "$work/record.js" tool/record_matches_js.dart > "$work/compile.txt" 2>&1 \
      || { tail -n 20 "$work/compile.txt"; differs "The recorder does not compile to JavaScript."; }
    for run in "${runs[@]}"; do
      # shellcheck disable=SC2086
      node "$web/record.mjs" "$work/record.js" --out "$work/matches.jsonl" $run > "$work/recorder.txt" 2>&1 \
        || { tail -n 20 "$work/recorder.txt"; differs "Dart as JavaScript could not record ($run)."; }
      node "$web/check.mjs" "$wasm" "$work/matches.jsonl" \
        || differs "The WebAssembly differs from Dart ($run)."
    done
    ;;
  *)
    echo "Usage: corsair_builds.sh native|web [--strict]" >&2
    exit 64
    ;;
esac
echo "Corsair builds ($kind): SAME."
