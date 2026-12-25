#!/usr/bin/env bash
set -euo pipefail

# Deterministic pre-review quality gate.
# Usage:
#   ./scripts/check.sh                     # Full workspace check
#   ./scripts/check.sh --quiet             # Single-line output on success (prints full errors on failure)
#   ./scripts/check.sh --quiet --changed   # Tests only changed packages and their dependents
#   ./scripts/check.sh --quiet --shard 1/3 # One of three shares of the full check, for CI; share 1 also does the rest
#   ./scripts/check.sh [--quiet] <pkg_dir> # Scoped test run for one package + workspace format/analyze/hygiene

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

QUIET=0
CHANGED=0
SHARD=
TARGETS=()
while [[ "$#" -gt 0 ]]; do
  arg="$1"
  shift
  case "$arg" in
    -q|--quiet) QUIET=1 ;;
    --changed) CHANGED=1 ;;
    --shard) SHARD="${1:?check.sh: --shard needs a share such as 1/3}"; shift ;;
    -*) echo "check.sh: unknown option $arg" >&2; exit 2 ;;
    *) TARGETS+=("$arg") ;;
  esac
done
if [[ -n "$SHARD" && ( "$CHANGED" -eq 1 || "${#TARGETS[@]}" -gt 0 ) ]]; then
  echo "check.sh: --shard splits the full check; use it alone" >&2
  exit 2
fi

run_step() {
  local label="$1"
  shift
  if [[ "$QUIET" -eq 1 ]]; then
    local out
    if ! out="$("$@" 2>&1)"; then
      echo "FAILED: $label" >&2
      printf '%s\n' "$out" >&2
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

run_tests_in() {
  local dir="${1%/}"
  [[ -f "$dir/pubspec.yaml" && -d "$dir/test" ]] || return 0

  if grep -qE '^[[:space:]]*sdk:[[:space:]]*flutter([[:space:]]|$)' "$dir/pubspec.yaml"; then
    run_step "Running flutter test in $dir..." bash -c "cd \"$dir\" && flutter test --reporter=failures-only"
  else
    run_step "Running dart test in $dir..." bash -c "cd \"$dir\" && dart test --reporter=failures-only"
  fi
}

if [[ "$CHANGED" -eq 1 ]]; then
  # Separate assignment, so a failure in changes.py stops the check.
  changed="$(./scripts/changes.py --packages)"
  for pkg_dir in $changed; do
    run_tests_in "$pkg_dir"
  done
elif [[ -n "$SHARD" ]]; then
  share="$(./scripts/changes.py --shard "$SHARD")"
  for pkg_dir in $share; do
    run_tests_in "$pkg_dir"
  done
elif [[ "${#TARGETS[@]}" -gt 0 ]]; then
  for pkg_dir in "${TARGETS[@]}"; do
    run_tests_in "$pkg_dir"
  done
else
  for pkg_dir in packages/* apps/*; do
    [[ -d "$pkg_dir" ]] || continue
    run_tests_in "$pkg_dir"
  done
fi

if [[ "$QUIET" -eq 1 ]]; then
  scope="all tests"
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
