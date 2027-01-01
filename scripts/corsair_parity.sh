#!/usr/bin/env bash
# Plays Corsair matches in Dart (packages/corsair_core, which says what is right)
# and replays every step in the Rust engine (rust/corsair_engine), which has to
# offer the same moves, refuse the same ones, and reach the same state.
# See rust/corsair_engine/PARITY.md.
#
#   ./scripts/corsair_parity.sh [--matches 300] [--seed 1] [--strict] [recorder options]
#
# Anything else goes to tool/record_matches.dart, for example
# `--catalog cards.json --every-card`. It only reports: the exit code is 0 also
# when the engines differ, unless `--strict`.
set -euo pipefail
cd "$(dirname "$0")/.."

matches=300 seed=1 strict=false rest=()
while (($#)); do
  case "$1" in
    --matches) matches="$2"; shift 2 ;;
    --seed) seed="$2"; shift 2 ;;
    --strict) strict=true; shift ;;
    # The recorder runs in its package, so a file is named from here.
    *) if [[ -f "$1" ]]; then rest+=("$(realpath "$1")"); else rest+=("$1"); fi; shift ;;
  esac
done

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
report="$work/report.txt"

differs() {
  echo "Corsair parity: DIFFERENT. $1" | tee -a "$report"
  [[ -z "${GITHUB_ACTIONS:-}" ]] || echo "::warning title=Corsair parity::$1"
  [[ -z "${GITHUB_STEP_SUMMARY:-}" ]] || cat "$report" >> "$GITHUB_STEP_SUMMARY"
  $strict && exit 1
  exit 0
}

# Built apart from a plain build: this one counts what it reaches and checks
# what the engine keeps between steps.
if ! cargo build --quiet --release --features coverage \
  --manifest-path rust/corsair_engine/Cargo.toml \
  --target-dir rust/corsair_engine/target/checked 2> "$work/build.txt"; then
  tail -n 30 "$work/build.txt"
  differs "The Rust engine does not build."
fi

mkfifo "$work/matches"
# The subshell holds the pipe open for writing, so that the replay reaches its
# end also when the recorder stops before it has opened the file.
(
  exec 3> "$work/matches"
  cd packages/corsair_core && dart run tool/record_matches.dart \
    --out "$work/matches" --matches "$matches" --seed "$seed" --wrong \
    "${rest[@]}" > "$work/recorder.txt" 2>&1
) &
replayed=0
rust/corsair_engine/target/checked/release/replay "$work/matches" --show 5 \
  2> "$work/replay.txt" | tee "$report" || replayed=$?
recorded=0
wait $! || recorded=$?
# Rust first: when it stops, the recorder stops too, with a broken pipe. When
# the recorder wrote nothing, the replay stops too, so both are shown.
if ((replayed)); then
  tail -n 30 "$work/replay.txt" | tee -a "$report"
  ((recorded)) && tail -n 30 "$work/recorder.txt" | tee -a "$report"
  differs "The Rust engine could not read the cards or finish the replay, or the recorder gave it nothing: see above."
fi
if ((recorded)); then
  tail -n 30 "$work/recorder.txt" | tee -a "$report"
  differs "The recorder in Dart stopped."
fi

whole="$(grep -E '^matches the same to the end: ' "$report" || true)"
[[ "$whole" =~ :\ ([0-9]+)\ of\ ([0-9]+)$ ]] || differs "The replay did not finish."
if [[ "${BASH_REMATCH[1]}" != "${BASH_REMATCH[2]}" || "${BASH_REMATCH[2]}" == 0 ]]; then
  differs "${BASH_REMATCH[1]} of ${BASH_REMATCH[2]} matches are the same in Rust. Nobody has to fix this in a PR: only the training of bots uses the Rust engine, and it catches up on its own."
fi
grep -qE '^abilities read and written back: [0-9]+, different: 0$' "$report" \
  || differs "Rust reads some abilities of the cards differently."
played="${BASH_REMATCH[2]}"
decks="$(grep -E '^decks that both check the same: ' "$report" || true)"
if [[ "$decks" =~ :\ ([0-9]+)\ of\ ([0-9]+)\  && "${BASH_REMATCH[1]}" != "${BASH_REMATCH[2]}" ]]; then
  differs "${BASH_REMATCH[1]} of ${BASH_REMATCH[2]} decks are checked the same in Rust."
fi
echo "Corsair parity: SAME. $played matches." | tee -a "$report"
[[ -z "${GITHUB_STEP_SUMMARY:-}" ]] || cat "$report" >> "$GITHUB_STEP_SUMMARY"
