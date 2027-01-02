#!/bin/sh
# Keeps a server that was built from a clone on the newest version of develop, and puts
# new cards live. Off until somebody turns it on. README.md, "Update by itself", explains it.
#
#   ./auto_update.sh status   What runs, what waits, and who is using Corsair. Changes nothing.
#   ./auto_update.sh on       From now on, look every minute (with cron).
#   ./auto_update.sh off      Stop that. What is built stays and waits.
#   ./auto_update.sh now      Update now, once, also while somebody has Corsair open or if it was held.
#   ./auto_update.sh run      What cron does: one look, and whatever is due.
set -eu
PATH="$PATH:/usr/local/bin:/usr/bin:/bin" # cron has a short one
cd "$(dirname "$0")"
here="$PWD"
state="$here/.auto_update"
mark="# corsair auto_update"
services="caddy corsair_server windows_app"
cards=branding/cards.json
# Only these change what runs here. The rest of the repository is for other apps.
parts="deploy/corsair apps/corsair apps/corsair_server packages/corsair_* packages/realm_* pubspec.yaml pubspec.lock .flutter-version"
# After a change of these, the images from before may not work any more.
one_way="deploy/corsair/compose.yaml deploy/corsair/create-database.sh apps/corsair_server/migrations packages/realm_auth/migrations"

say() { echo "$(date -u '+%Y-%m-%d %H:%M:%S') $*" | tee -a "$state/log"; }
# Says it once, and not again every minute.
say_once() {
  [ "$(cat "$state/said" 2> /dev/null || true)" != "$*" ] || return 0
  say "$*"
  echo "$*" > "$state/said"
}
stop() { say_once "STOPPED: $*"; exit 1; }
is_number() { case "$1" in '' | *[!0-9]*) return 1 ;; esac; }
short() { git log -1 --abbrev=12 --format=%h_%cs "${1:-HEAD}"; }

# --- Who is using Corsair -----------------------------------------------------

# Matches, rooms, players who wait, and tournaments, and the minutes since anybody did
# something: "0|12".
activity() {
  docker compose exec -T postgres psql -U postgres -d corsair -XAt -v ON_ERROR_STOP=1 -c "
    SELECT (SELECT count(*) FROM matches WHERE status = 'active')
      + (SELECT count(*) FROM rooms WHERE status IN ('waiting', 'active'))
      + (SELECT count(*) FROM matchmaking_queue WHERE matched_match_id IS NULL)
      + (SELECT count(*) FROM arena_runs WHERE waiting_since IS NOT NULL)
      + (SELECT count(*) FROM tournaments WHERE status = 'running'),
      (SELECT coalesce(floor(extract(epoch FROM now() - max(last_used_at)) / 60), 9999)::int FROM sessions)" < /dev/null
}

# Each app that is open keeps a connection.
connections() {
  list="$(docker compose exec -T caddy netstat -tn < /dev/null)" || return 1
  echo "$list" | awk '$6 == "ESTABLISHED" && $4 ~ /:443$/ { n++ } END { print n + 0 }'
}

# Sets open, idle, and connected, or fails: then nobody knows, and nothing restarts.
look() {
  seen="$(activity)" && connected="$(connections)" || return 1
  open="${seen%%|*}" idle="${seen#*|}"
  is_number "$open" && is_number "$idle" && is_number "$connected"
}

# A match against the bot without a connection is invisible here. It goes on without the server.
is_quiet() {
  [ "$open" -eq 0 ] || return 1
  [ "$idle" -ge 30 ] || { [ "$connected" -eq 0 ] && [ "$idle" -ge 5 ]; }
}

# --- What is new ----------------------------------------------------------------

image_of() { docker inspect --format '{{.Config.Image}}' "$(docker compose ps --quiet "$1")"; }
running() { docker inspect --format '{{.Image}}' "$(docker compose ps --quiet "$1")"; }
newest() { docker image inspect --format '{{.Id}}' "$1"; }

has_new_images() {
  for service in $services; do
    name="$(image_of "$service")" && old="$(running "$service")" && new="$(newest "$name")" || stop "$service does not run."
    [ "$old" = "$new" ] || return 0
  done
  return 1
}

# A file that changed just now may still be on its way.
has_new_cards() { [ -n "$(find "$cards.new" -mmin +1 2> /dev/null)" ]; }

# Gets and builds the newest version, if it changes anything here.
build() {
  [ -z "$(git status --porcelain --untracked-files=no)" ] || stop "somebody changed files of this clone. Commit or undo that."
  git fetch --quiet origin develop || { say_once "GitHub does not answer. The next try is in 5 minutes."; return 0; }
  ! git merge-base --is-ancestor origin/develop HEAD || return 0
  [ "$(git symbolic-ref --short HEAD 2> /dev/null)" = develop ] || stop "this clone is not on the branch develop."
  git merge-base --is-ancestor HEAD origin/develop || stop "this clone has commits of its own."
  # Patterns for Git, not for the shell.
  set -f
  changed="$(cd ../.. && git diff --name-only HEAD origin/develop -- $parts)"
  held="$(cd ../.. && git diff --name-only HEAD origin/develop -- $one_way)"
  set +f
  [ -n "$changed" ] || return 0
  free="$(df -Pk . | awk 'NR == 2 { print int($4 / 1048576) }')"
  [ "$free" -ge 10 ] || stop "only $free GB of the disk are free, and a build needs 10."

  say "Building $(short origin/develop)."
  [ -z "$held" ] || echo "$held" > "$state/held"
  echo building > "$state/build"
  git merge --quiet --ff-only origin/develop
  finish_build
}

# Also after a build that failed or was cut off. The images only count when all are built.
finish_build() {
  if ! docker compose build --pull --build-arg "CORSAIR_BUILD=$(short)" > "$state/build.log" 2>&1 < /dev/null; then
    echo failed > "$state/build"
    stop "$(short) could not be built. The reason is at the end of $state/build.log. The next version is tried again."
  fi
  rm -f "$state/build"
  say "Built $(short)."
  # Only images of Corsair that nothing uses, and old steps of builds.
  docker image prune --force --filter until=72h --filter label=com.docker.compose.project=corsair > /dev/null 2>&1 || true
  docker builder prune --force --filter until=72h > /dev/null 2>&1 || true
}

# --- Going live -----------------------------------------------------------------

start() { docker compose up --detach --no-build --wait --wait-timeout 180 --force-recreate > "$state/up.log" 2>&1 < /dev/null; }

go_live() {
  saved="$(docker compose exec -T backup sh /backup.sh now 2>&1 < /dev/null)" || stop "no backup, so no update: $saved"
  # The backup took a while.
  look || stop "nobody knows any more who is using Corsair."
  [ "$open" -eq 0 ] || { say "Somebody began a match or a room. The update waits."; return 0; }
  [ "$1" = now ] || is_quiet || { say "Somebody came back. The update waits."; return 0; }

  # What runs now, for going back.
  names=
  for service in $services; do
    name="$(image_of "$service")" && old="$(running "$service")" && docker tag "$old" "${name%:*}:before" || stop "the running images cannot be kept, so no update."
    names="$names $name"
  done
  with_cards=
  if has_new_cards; then
    with_cards=yes
    [ ! -e "$cards" ] || cp -p "$cards" "$cards.old"
    mv "$cards.new" "$cards"
    chmod a+r "$cards"
  fi
  if start; then
    rm -f "$state/held" "$state/said"
    say "LIVE: $(short)${with_cards:+, with new cards}."
    return 0
  fi

  cp "$state/up.log" "$state/failed.log"
  docker compose logs --no-log-prefix --tail 100 corsair_server >> "$state/failed.log" 2>&1 || true
  if [ -s "$state/held" ]; then
    stop "$(short) does not start, and it changed the database or compose.yaml, so somebody has to go back by hand (README.md). See $state/failed.log."
  fi
  if [ -n "$with_cards" ]; then
    mv "$cards" "$cards.refused"
    [ ! -e "$cards.old" ] || cp -p "$cards.old" "$cards"
  fi
  for name in $names; do docker tag "${name%:*}:before" "$name"; done
  start || stop "$(short) does not start, and neither does the version before. See $state/failed.log and $state/up.log."
  stop "$(short)${with_cards:+ with the new cards} does not start, so the version from before is back. See $state/failed.log. The next version is tried again."
}

run() { # $1 is `now` or `quiet`.
  if [ "$1" = now ] || [ -z "$(find "$state/looked" -mmin -5 2> /dev/null)" ]; then
    touch "$state/looked"
    build
  fi
  if [ -e "$state/build" ]; then
    # A build that failed is not repeated by itself, but one that was cut off is.
    [ "$(cat "$state/build")" = building ] || [ "$1" = now ] || return 0
    finish_build
  fi
  has_new_images || has_new_cards || { rm -f "$state/held"; [ "$1" != now ] || say "Nothing new."; return 0; }
  if [ "$1" != now ] && [ -s "$state/held" ]; then
    say_once "WAITS FOR YOU: $(short) changes the database or compose.yaml, and there is no simple way back from that. \`./auto_update.sh now\` puts it live."
    return 0
  fi
  look || stop "nobody knows who is using Corsair, so nothing restarts."
  if [ "$1" = now ]; then
    [ "$open" -eq 0 ] || stop "there are $open online matches, rooms, waiting players, or tournaments. Try again after them."
  elif ! is_quiet; then
    say_once "$(short) waits until nobody is using Corsair."
    return 0
  fi
  go_live "$1"
}

# --- On, off, and status ----------------------------------------------------------

entries() { crontab -l 2> /dev/null | grep -vF "$mark" || true; }
is_on() { crontab -l 2> /dev/null | grep -qF "$mark"; }

turn_on() {
  command -v crontab > /dev/null || stop "there is no cron here. Install it first."
  docker compose ps --quiet corsair_server | grep -q . || stop "Corsair does not run here."
  git rev-parse --git-dir > /dev/null 2>&1 || stop "this is no clone. Releases are updated with install.sh."
  case "$here" in *[\'%]*) stop "cron cannot use a folder with this name: $here" ;; esac
  { entries; echo "* * * * * '$here/auto_update.sh' run > /dev/null 2>&1 $mark"; } | crontab -
  say "Turned on."
}

turn_off() {
  entries | crontab -
  say "Turned off."
}

status() {
  if is_on; then echo "On: looks every minute."; else echo "Off."; fi
  echo "This clone is at $(short)."
  if has_new_images; then echo "Built and waiting."; else echo "No built version is waiting."; fi
  ! has_new_cards || echo "New cards are waiting."
  [ ! -s "$state/held" ] || echo "Needs \`./auto_update.sh now\`, because it changes the database or compose.yaml."
  if look; then
    echo "Online matches, rooms, waiting players, and tournaments: $open. Open connections: $connected. Last used $idle minutes ago."
    if is_quiet; then echo "An update could go live now."; else echo "An update would wait."; fi
  else
    echo "Nobody knows who is using Corsair."
  fi
  [ ! -e "$state/log" ] || { echo; tail -n 10 "$state/log"; }
}

main() {
  mkdir -p "$state"
  chmod 700 "$state"
  case "${1:-}" in
    status) status ;;
    on) turn_on ;;
    off) turn_off ;;
    now | run)
      # Only one at a time. cron comes again in a minute.
      exec 9> "$state/lock"
      if [ "$1" = now ]; then flock 9; run now; else flock -n 9 || exit 0; run quiet; fi
      ;;
    *) sed -n '2,10s/^# \{0,1\}//p' "$here/auto_update.sh"; exit 64 ;;
  esac
}

# The shell has read all of this before it starts, because an update replaces this file.
main "$@"; exit
