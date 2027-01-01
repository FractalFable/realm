#!/usr/bin/env bash
# Opens Corsair's macOS app as a person does, fills the screen with the keys of
# macOS, and checks that it closes and is as before at the next start.
#
#   ./scripts/test_macos_app.sh path/to/Corsair.app folder/for/screenshots
#
# Only for CI: it uses the real storage of the app.
set -euo pipefail
app="$1" pictures="$2"
kept="$HOME/Library/Application Support/Realm/corsair/window.fullscreen.txt"
[[ -n "${CI:-}" ]] || { echo "This is only for CI." >&2; exit 64; }

fail() {
  screencapture -x "$pictures/macos-failed.png" || true
  echo "$1 Its windows: $(ask 'get windows')" >&2
  exit 1
}

# Waits up to 30 seconds until the rest of the command works.
wait_for() {
  local what="$1"
  shift
  for _ in $(seq 60); do
    if "$@"; then return; fi
    sleep 0.5
  done
  fail "$what"
}

ask() {
  osascript -e "tell application \"System Events\" to tell process \"Corsair\" to $1" 2>&1
}
runs() { pgrep -x Corsair > /dev/null; }
is_gone() { ! runs; }
has_window() { [[ "$(ask 'get title of window 1')" == Corsair ]]; }
says_full() { ask 'get value of attribute "AXFullScreen" of window 1'; }
is_full() { [[ "$(says_full)" == "$1" ]]; }

# Does something in the app as a person would, or says why it cannot.
use() {
  local said
  said="$(ask "$1")" || fail "System Events cannot $1: $said"
}

start() {
  open "$app"
  wait_for "It shows no window with its name." has_window
  sleep 5
  runs || fail "It ended by itself."
}

codesign --verify --deep --strict "$app"
rm -f "$kept"

start
said="$(says_full)" || true
[[ "$said" == false ]] || fail "It fills the screen at first, or does not say so: $said."
screencapture -x "$pictures/macos-app.png"
use 'set frontmost to true'
use 'keystroke "f" using {control down, command down}'
wait_for "The keys do not fill the screen." is_full true
wait_for "It does not keep that it fills the screen." test -f "$kept"
sleep 2
screencapture -x "$pictures/macos-fullscreen.png"
use 'keystroke "q" using command down'
wait_for "It does not quit." is_gone

start
wait_for "It does not fill the screen at the next start." is_full true
sleep 2
use 'keystroke "f" using {control down, command down}'
wait_for "The keys do not bring the window back." is_full false
wait_for "It keeps that it fills the screen." test ! -f "$kept"
sleep 1
use 'click (first button of window 1 whose subrole is "AXCloseButton")'
wait_for "The button of the window does not close it." is_gone
echo "The app opens, fills the screen, and closes."
