#!/usr/bin/env bash
set -euo pipefail

# Deterministic pre-review quality gate.
# Usage:
#   ./scripts/check.sh                     # Full workspace check
#   ./scripts/check.sh --quiet             # Single-line output on success (prints full errors on failure)
#   ./scripts/check.sh --quiet --changed   # Tests only changed packages and their dependents
#   ./scripts/check.sh --quiet --shard 1/4 # One of four shares of the full check, for CI; share 1 also does the rest
#   ./scripts/check.sh --quiet --static    # Everything but the tests of packages
#   ./scripts/check.sh [--quiet] <pkg_dir> # Scoped test run for one package + workspace format/analyze/hygiene

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

# How many packages are tested at once. Each may use a gigabyte of memory or two.
JOBS=3
ALONE=packages/corsair_core # its bots compute for so long that beside others they run out of time
CORES="$(getconf _NPROCESSORS_ONLN)" # by itself, a test run uses only half of them
QUIET=0
CHANGED=0
SHARD=
STATIC=0
TARGETS=()
while [[ "$#" -gt 0 ]]; do
  arg="$1"
  shift
  case "$arg" in
    -q|--quiet) QUIET=1 ;;
    --changed) CHANGED=1 ;;
    --static) STATIC=1 ;;
    --shard) SHARD="${1:?check.sh: --shard needs a share such as 1/4}"; shift ;;
    -*) echo "check.sh: unknown option $arg" >&2; exit 2 ;;
    *) TARGETS+=("$arg") ;;
  esac
done
if [[ -n "$SHARD" && ( "$CHANGED" -eq 1 || "${#TARGETS[@]}" -gt 0 ) ]]; then
  echo "check.sh: --shard splits the full check; use it alone" >&2
  exit 2
fi

if [[ "$STATIC" -eq 1 && ( -n "$SHARD" || "$CHANGED" -eq 1 || "${#TARGETS[@]}" -gt 0 ) ]]; then
  echo "check.sh: --static runs no tests of packages; use it alone" >&2
  exit 2
fi
# ship.py does not repeat the tests of files that have passed them (`was_tested`).
# Another base would leave out packages that the PR changes.
TREE=
[[ "$CHANGED" -eq 0 || "${REALM_BASE:-origin/develop}" != origin/develop ]] || TREE="$(./scripts/changes.py --tree)"

run_step() {
  local label="$1"
  shift
  if [[ "$QUIET" -eq 1 ]]; then
    local out
    if ! out="$("$@" 2>&1)"; then
      printf 'FAILED: %s\n%s\n' "$label" "$out" >&2 # at once, so that two do not mix
      return 1
    fi
  else
    echo "==> $label"
    "$@"
  fi
}

if [[ -z "$SHARD" || "$SHARD" == 1/* ]]; then
  run_step "Checking formatting..." dart format --output=none --set-exit-if-changed .
  run_step "Running workspace static analysis..." dart analyze --fatal-infos
  run_step "Running deterministic hygiene checks..." ./scripts/check_hygiene.py
  run_step "Testing scripts..." python3 -m unittest discover -s scripts -p "test_*.py"
fi

# $1 is a package, or a part of one such as packages/x#1/3 (SPLIT_TESTS in changes.py).
run_tests_in() {
  local dir="${1%/}" part="" files=""
  if [[ "$dir" == *"#"* ]]; then
    part="$dir" dir="${dir%%#*}"
    files="$(./scripts/changes.py --test-files "$part")" || return 1
    [[ -n "$files" ]] || { echo "check.sh: no test files in $part" >&2; return 1; }
    files="${files//$'\n'/ }"
  fi
  [[ -f "$dir/pubspec.yaml" && -d "$dir/test" ]] || return 0
  local start="$SECONDS"

  if grep -qE '^[[:space:]]*sdk:[[:space:]]*flutter([[:space:]]|$)' "$dir/pubspec.yaml"; then
    run_step "Running flutter test in $dir..." bash -c "cd \"$dir\" && flutter test --concurrency=$CORES --reporter=failures-only $files"
  else
    run_step "Running dart test in $dir..." bash -c "cd \"$dir\" && dart test --concurrency=$CORES --timeout=2x --reporter=failures-only $files"
    local web
    web="$(cd "$dir" && grep -ls "^@Tags(\['web'\])" ${files:-test/*_test.dart} | tr '\n' ' ' || true)"
    if [[ -n "$web" ]]; then
      run_step "Running the web tests in $dir..." bash -c "cd \"$dir\" && dart test --platform=node --reporter=failures-only $web"
    fi
  fi
  # For SLOW_TESTS in changes.py.
  [[ -z "$SHARD" ]] || echo "$((SECONDS - start)) s: ${part:-$dir}"
}

# Several packages at once, because one seldom keeps more than one core busy. Each
# waits for its turn, and all run, so that one round shows every failure.
run_tests() {
  local dir slots before="" started=0 marks
  marks="$(mktemp -d)"
  for dir in "$@"; do
    slots="$JOBS"
    [[ "${dir%/}" != "$ALONE" && "$before" != "$ALONE" ]] || slots=1
    while [[ "$(jobs -rp | wc -l)" -ge "$slots" ]]; do sleep 0.2; done
    before="${dir%/}"
    # A mark for each that passed: in a long run, bash forgets the exit codes of
    # those that ended early, so `wait <pid>` cannot tell.
    (run_tests_in "$dir"; : > "$marks/$started") &
    started=$((started + 1))
  done
  wait
  local passed
  passed="$(find "$marks" -type f | wc -l)"
  rm -rf "$marks"
  if [[ "$passed" -ne "$started" ]]; then
    echo "check.sh: tests of $((started - passed)) of $started packages did not pass" >&2
    return 1
  fi
}

if [[ "$CHANGED" -eq 1 ]]; then
  # Separate assignment, so a failure in changes.py stops the check.
  changed="$(./scripts/changes.py --packages)"
  # shellcheck disable=SC2086 # one word per package
  run_tests $changed
elif [[ -n "$SHARD" ]]; then
  share="$(./scripts/changes.py --shard "$SHARD")"
  # shellcheck disable=SC2086
  run_tests $share
elif [[ "$STATIC" -eq 1 ]]; then
  :
elif [[ "${#TARGETS[@]}" -gt 0 ]]; then
  run_tests "${TARGETS[@]}"
else
  run_tests packages/* apps/*
fi

# Only if nobody has edited a file meanwhile.
[[ -z "$TREE" || "$(./scripts/changes.py --tree)" != "$TREE" ]] || ./scripts/changes.py --tested "$TREE"

if [[ "$QUIET" -eq 1 ]]; then
  scope="all tests"
  [[ "$STATIC" -eq 0 ]] || scope="script tests (no package)"
  [[ "${#TARGETS[@]}" -gt 0 ]] && scope="tests in ${TARGETS[*]}"
  if [[ "$CHANGED" -eq 1 ]]; then
    scope="tests in ${changed//$'\n'/ }"
    [[ -n "$changed" ]] || scope="script tests (no package changed)"
  fi
  if [[ -n "$SHARD" ]]; then
    scope="tests in ${share//$'\n'/ }"
    [[ "$SHARD" == 1/* ]] || { echo "CHECK_OK: ${scope} passed."; exit 0; }
  fi
  echo "CHECK_OK: format, analyze, hygiene, and ${scope} passed."
else
  echo "==> All deterministic checks passed!"
fi
