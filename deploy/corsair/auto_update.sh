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

say() { echo "$(date -u '+%Y-%m-%d %H:%M:%S') $*" | tee -a "$state/log" || true; }
# Says it once, and not again every minute.
say_once() {
  [ "$(cat "$state/said" 2> /dev/null || true)" != "$*" ] || return 0
  say "$*"
  echo "$*" > "$state/said"
}
stop() { say_once "STOPPED: $*"; exit 1; }
is_number() { case "$1" in '' | *[!0-9]*) return 1 ;; esac; }
short() { git log -1 --abbrev=12 --format=%h_%cs "${1:-HEAD}"; }
commit() { git rev-parse --verify --quiet "$1^{commit}"; }

# --- Who is using Corsair -----------------------------------------------------

# Matches, rooms, players who wait, and tournaments, and the minutes since anybody did
# something: "0|12". Without the ones that were left open: nothing ends a match when both
# players close the app, or takes one who closes it out of the queue.
activity() {
  docker compose exec -T postgres psql -U postgres -d corsair -XAt -v ON_ERROR_STOP=1 -c "
    SELECT (SELECT count(*) FROM matches m WHERE status = 'active' AND greatest(started_at,
        (SELECT max(created_at) FROM match_actions a WHERE a.match_id = m.id)) > now() - interval '1 hour')
      + (SELECT count(*) FROM rooms WHERE status = 'waiting' AND created_at > now() - interval '1 hour')
      + (SELECT count(*) FROM matchmaking_queue WHERE matched_match_id IS NULL AND enqueued_at > now() - interval '1 hour')
      + (SELECT count(*) FROM arena_runs WHERE asked_at > now() - interval '2 minutes')
      + (SELECT count(*) FROM tournaments WHERE status = 'running' AND changed_at > now() - interval '1 hour'),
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

# Also of a service that has stopped.
container() { docker compose ps --all --quiet "$1" | head -1; }
image_of() { docker inspect --format '{{.Config.Image}}' "$(container "$1")"; }
running() { docker inspect --format '{{.Image}}' "$(container "$1")"; }
newest() { docker image inspect --format '{{.Id}}' "$1"; }

has_new_images() {
  # Of a build that failed, only some may be there.
  [ ! -e "$state/partial" ] || return 1
  for service in $services; do
    name="$(image_of "$service")" && old="$(running "$service")" && new="$(newest "$name")" || stop "$service is missing. Start Corsair by hand (README.md)."
    [ "$old" = "$new" ] || return 0
  done
  return 1
}

# The commit that runs, or nothing if nobody knows: its images say when it was made.
live() {
  made="$(docker compose exec -T caddy cat /windows_app_newest < /dev/null 2> /dev/null)" && is_number "$made" || return 0
  TZ=UTC git log --date=format-local:%Y%m%d%H%M%S --format='%cd %H' HEAD | awk -v made="$made" '$1 == made { last = $2 } END { print last }'
}

# Whether the images from before may not work after what is built.
needs_somebody() {
  from="$(live)"
  [ -n "$from" ] || return 0
  # Patterns for Git, not for the shell.
  ! (set -f && cd ../.. && git diff --quiet "$from" HEAD -- $one_way)
}

# What an update would start, for messages.
what() { if has_new_images; then short; else echo "The same version"; fi; }

# A file that changed just now may still be on its way.
has_new_cards() { [ -n "$(find "$cards.new" -mmin +1 2> /dev/null)" ]; }

# Gets and builds the newest version, if it changes anything here. $1 is `now` or `quiet`.
build() {
  [ -z "$(git status --porcelain --untracked-files=no)" ] || stop "somebody changed files of this clone. Commit or undo that."
  GIT_TERMINAL_PROMPT=0 timeout 120 git fetch --quiet origin develop || { say_once "GitHub does not answer. The next try is in 5 minutes."; return 0; }
  if git merge-base --is-ancestor origin/develop HEAD; then
    to=HEAD
  else
    [ "$(git symbolic-ref --short HEAD 2> /dev/null)" = develop ] || stop "this clone is not on the branch develop."
    git merge-base --is-ancestor HEAD origin/develop || stop "this clone has commits of its own."
    to=origin/develop
  fi
  target="$(commit "$to")"
  [ "$target" != "$(cat "$state/built" 2> /dev/null || true)" ] || return 0
  [ "$1" = now ] || [ "$target" != "$(cat "$state/failed" 2> /dev/null || true)" ] || return 0
  # Compared with what was built last, or else with what runs.
  from="$(commit "$(cat "$state/built" 2> /dev/null || live)" || true)"
  if [ -n "$from" ] && [ ! -e "$state/partial" ] && (set -f && cd ../.. && git diff --quiet "$from" "$target" -- $parts); then return 0; fi
  free="$(df -Pk . | awk 'NR == 2 { print int($4 / 1048576) }')"
  [ "$free" -ge 10 ] || stop "only $free GB of the disk are free, and a build needs 10."

  [ "$to" = HEAD ] || git merge --quiet --ff-only origin/develop || stop "Git could not change this clone to $(short origin/develop)."
  say "Building $(short)."
  touch "$state/partial"
  if ! timeout 3600 docker compose build --pull --build-arg "CORSAIR_BUILD=$(short)" > "$state/build.log" 2>&1 < /dev/null; then
    echo "$target" > "$state/failed"
    stop "$(short) could not be built. The reason is at the end of $state/build.log. The next change is tried again, or this one with \`./auto_update.sh now\`."
  fi
  echo "$target" > "$state/built"
  rm -f "$state/partial" "$state/failed"
  say "Built $(short)."
  # Only images of Corsair that nothing uses, and old steps of builds.
  docker image prune --force --filter until=72h --filter label=com.docker.compose.project=corsair > /dev/null 2>&1 || true
  docker builder prune --force --filter until=72h > /dev/null 2>&1 || true
}

# --- Going live -----------------------------------------------------------------

start() { docker compose up --detach --no-build --wait --wait-timeout 180 "$@" > "$state/up.log" 2>&1 < /dev/null; }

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
    # Of a build that failed, nothing goes live. New cards still do.
    [ ! -e "$state/partial" ] || docker tag "$old" "$name"
    names="$names $name"
  done
  way_back=yes going_back= with_cards=
  # With the same images, going back only brings back the cards.
  ! has_new_images || ! needs_somebody || way_back=
  what="$(what)"
  ! has_new_cards || with_cards=yes
  keep_going
  finish
}

# From here on, the next look finishes what was cut off.
keep_going() {
  printf "names='%s' what='%s' way_back=%s going_back=%s with_cards=%s complete=yes\n" \
    "$names" "$what" "$way_back" "$going_back" "$with_cards" > "$state/going.new"
  sync "$state/going.new" # Or a power failure could leave it empty.
  mv "$state/going.new" "$state/going"
}

# Does what $state/going says, from the beginning or from where it was cut off.
finish() {
  # Later tries to go back leave alone what runs.
  force=
  if [ -z "$going_back" ]; then
    if [ "$with_cards" = yes ]; then
      if [ -e "$cards.new" ]; then
        rm -f "$cards.old"
        [ ! -e "$cards" ] || cp -p "$cards" "$cards.old"
        chmod a+r "$cards.new"
        mv "$cards.new" "$cards"
      fi
      with_cards=there
      keep_going
    fi
    force=--force-recreate
    if start $force; then
      rm -f "$state/going" "$state/said"
      runs="$(live)"
      say "LIVE: $([ -z "$runs" ] && echo "$what" || short "$runs")${with_cards:+, with new cards}."
      return 0
    fi
    cp "$state/up.log" "$state/failed.log"
    docker compose logs --no-log-prefix --tail 100 corsair_server >> "$state/failed.log" 2>&1 || true
    if [ -z "$way_back" ]; then
      rm -f "$state/going"
      stop "$what${with_cards:+ with the new cards} does not start, and there is no simple way back, so somebody has to do it by hand (README.md). See $state/failed.log."
    fi
    [ -z "$with_cards" ] || cp -p "$cards" "$cards.refused"
    going_back=yes
    keep_going
  fi

  [ -z "$with_cards" ] || [ ! -e "$cards.old" ] || cp -p "$cards.old" "$cards"
  for name in $names; do docker tag "${name%:*}:before" "$name"; done
  start $force || stop "$what${with_cards:+ with the new cards} does not start, and neither does the version before. That is tried again every minute until \`./auto_update.sh off\`. See $state/failed.log and $state/up.log."
  rm -f "$state/going"
  stop "$what${with_cards:+ with the new cards} does not start, so the version from before is back. See $state/failed.log. The next change is tried again."
}

run() { # $1 is `now` or `quiet`.
  trap '' HUP # An update goes on when the connection of whoever began it ends.
  complete=
  [ ! -e "$state/going" ] || . "$state/going"
  if [ -z "$complete" ]; then
    rm -f "$state/going" # Damaged. What it was about still waits, and begins again.
  else
    [ -n "$going_back" ] || say "The last restart was cut off. It goes on."
    finish
  fi
  if [ "$1" = now ] || [ -z "$(find "$state/looked" -mmin -5 2> /dev/null)" ]; then
    touch "$state/looked"
    build "$1"
  fi
  if ! has_new_images && ! has_new_cards; then
    [ "$1" != now ] || say "Nothing new."
    return 0
  fi
  # New cards, too, because they restart with the compose.yaml of this clone.
  if [ "$1" != now ] && needs_somebody; then
    say_once "WAITS FOR YOU: $(short), this clone, changes the database or compose.yaml, or nobody knows what runs, so there may be no simple way back. \`./auto_update.sh now\` puts it live."
    return 0
  fi
  look || stop "nobody knows who is using Corsair, so nothing restarts."
  if [ "$1" = now ]; then
    [ "$open" -eq 0 ] || stop "there are $open online matches, rooms, waiting players, or tournaments. Try again after them."
  elif ! is_quiet; then
    say_once "$(what) waits until nobody is using Corsair."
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
  if ! has_new_images; then
    echo "No built version is waiting."
  elif needs_somebody; then
    echo "Built. Needs \`./auto_update.sh now\`, because it changes the database or compose.yaml, or nobody knows what runs."
  else
    echo "Built and waiting."
  fi
  [ ! -e "$state/partial" ] || echo "The last build failed or is going on."
  ! has_new_cards || echo "New cards are waiting.$(! needs_somebody || echo " They need \`./auto_update.sh now\`, too, if compose.yaml or the database changed.")"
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
      if [ "$1" = now ]; then flock -w 1800 9 || stop "another update is still going on."; run now; else flock -n 9 || exit 0; run quiet; fi
      ;;
    *) sed -n '2,10s/^# \{0,1\}//p' "$here/auto_update.sh"; exit 64 ;;
  esac
}

# The shell has read all of this before it starts, because an update replaces this file.
main "$@"; exit
