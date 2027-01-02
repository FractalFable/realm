#!/usr/bin/env bash
# Installs Corsair from deploy/corsair as its README says, plays in a real
# browser, and restores a backup, also on a new server. Needs Docker, Node with
# Playwright, and ports 80 and 443. Everything it creates is gone afterwards.
#
#   ./scripts/test_deploy_corsair.sh [--no-build]
#   ./scripts/test_deploy_corsair.sh --release <folder>
#
# The second one tests an unpacked release (scripts/release_bundle.py) instead of
# deploy/corsair. Its images have to be on this computer already.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
folder="$root/deploy/corsair"
[[ "${1:-}" != --release ]] || folder="${2:?--release needs a folder}"
cd "$folder"

fail() { echo "DEPLOY_FAILED: $*" >&2; exit 1; }

# These would belong to a real installation, which this must not touch.
for path in .env secrets backups branding .auto_update; do
  [[ ! -e "$path" ]] || fail "$folder/$path is already there"
done
export COMPOSE_PROJECT_NAME=corsair_test
export DOMAIN=localhost
# Set further down, to one that this test controls.
export CORSAIR_WINDOWS_APP_URL=
local_ports="$(mktemp --suffix=.yaml)"
kept="$(mktemp --directory)"
# As the README says for a machine without IPv6.
[[ -e /proc/sys/net/ipv6 ]] || export IPV6=false

clean_up() {
  local status=$?
  if ((status != 0)); then
    docker compose logs --tail 40 >&2 || true
    # Whatever has these ports keeps Caddy from starting.
    echo "Listening on ports 80 and 443:" >&2
    sudo -n ss -Htlnp '( sport = :80 or sport = :443 )' >&2 || true
  fi
  docker rm --force corsair_test_source > /dev/null 2>&1 || true
  docker compose down --volumes --timeout 5 > /dev/null 2>&1 || true
  # Docker made the backup folder, so it belongs to root.
  docker run --rm --volume "$PWD:/here" postgres:16-alpine rm -rf /here/backups || true
  rm -rf .env secrets branding .auto_update "$local_ports" "$kept"
}
trap clean_up EXIT
trap 'echo "DEPLOY_FAILED: line $LINENO" >&2' ERR

./init.sh

# The owner's own cards, as the README says.
sed -n '/^   ```json$/,/^   ```$/p' "$root/deploy/corsair/README.md" | sed '1d;$d' > branding/cards.json
chmod -R a+rX branding
export CORSAIR_CARD_PACK_URL=https://localhost/branding/cards.json

# The ports that compose.yaml opens, but only on 127.0.0.1: GitHub's own proxy
# has port 443 of 127.0.0.2, so all addresses at once are no longer free there.
docker compose config --format json | python3 -c '
import json, sys
ports = json.load(sys.stdin)["services"]["caddy"]["ports"]
if any("host_ip" in port for port in ports):
    sys.exit("DEPLOY_FAILED: only some addresses can reach Caddy")
ports = [{**port, "host_ip": "127.0.0.1"} for port in ports]
print("services: {caddy: {ports: !override", json.dumps(ports), "}}")
' > "$local_ports"
export COMPOSE_FILE="compose.yaml:$local_ports"
case "${1:-}" in
  --no-build) ;;
  # Not downloaded: a release is tested before anybody can get it.
  --release) docker compose config --images | grep "^ghcr.io/" | xargs docker image inspect > /dev/null ;;
  *) docker compose build --quiet ;;
esac
docker compose up --detach --no-build --wait --wait-timeout 120

player=(node "$root/scripts/play_corsair_match.mjs")
played="$("${player[@]}" play https://localhost)"
"${player[@]}" offline https://localhost || fail "the app needs a connection"

# Nobody told the build which version it is, except for a release.
wanted="$(git -C "$root" log -1 --abbrev=12 --format=%h_%cs)"
if [[ "${1:-}" == --release ]]; then
  wanted="$(cat VERSION) (${wanted:0:12})"
elif [[ -n "$(git -C "$root" status --porcelain --untracked-files=no -- apps/corsair packages pubspec.lock)" ]]; then
  wanted+="+changed"
fi
version="$("${player[@]}" version https://localhost)" || fail "the settings show no version"
[[ "$version" == "$wanted" ]] || fail "the settings show the version $version, not $wanted"

# The owner's cards and files are only for players.
session="$kept/session"
answer() { curl -ksS --location --cookie "$session" --output "$kept/answer" --write-out '%{http_code}' "https://localhost/$1"; }
for path in api/v1/corsair/card-pack branding/cards.json api/v1/corsair/branding/cards.json; do
  [[ "$(answer "$path")" == 401 ]] || fail "guests can get /$path"
done
curl -fksS --cookie-jar "$session" --output /dev/null --json '{"email": "red@example.com", "password": "seven calm harbors"}' \
  --header 'Sec-Fetch-Site: same-origin' https://localhost/api/v1/auth/sign-in
for path in api/v1/corsair/card-pack branding/cards.json; do
  [[ "$(answer "$path")" == 200 ]] || fail "players cannot get /$path"
  grep -q '"OWN-002"' "$kept/answer" || fail "the owner's cards are missing in /$path"
done

# The app for Windows, from a source that has one for this server, one that is
# newer than it, and one that is damaged.
source="$kept/source"
mkdir -p "$source/app" && chmod 755 "$kept"
echo '{}' > "$source/app/update.json"
printf 'the program\n' > "$source/app/Corsair.exe"
tar -czf "$source/corsair-windows-1-a.tar.gz" -C "$source/app" .
sum="$(sha256sum "$source/corsair-windows-1-a.tar.gz" | cut -d' ' -f1)"
printf '%s\n' "99990101000000 corsair-windows-9-c.tar.gz $sum" "1 corsair-windows-1-a.tar.gz $sum" > "$source/index.txt"
chmod -R a+rX "$source"
caddy="$(docker compose config --images | grep caddy | head -1)"
docker run --rm --detach --name corsair_test_source --network corsair_test_edge --volume "$source:/www:ro" \
  "$caddy" caddy file-server --root /www --listen :8000 > /dev/null
[[ "$(answer windows/Corsair.exe)" == 404 ]] || fail "there is an app for Windows from nowhere"
get_windows_app() { CORSAIR_WINDOWS_APP_URL=http://corsair_test_source:8000 docker compose up --detach --no-build --force-recreate windows_app 2> /dev/null; }
says() { for _ in {1..30}; do ! docker compose logs windows_app 2>&1 | grep -q "$1" || return 0; sleep 1; done; fail "windows_app does not say: $1"; }
get_windows_app
says "Players get corsair-windows-1-a.tar.gz"
[[ "$(curl -fksS https://localhost/windows/Corsair.exe)" == $'the program\nserver=https://localhost' ]] || fail "the app for Windows does not know its server"
[[ "$(curl -fksS https://localhost/windows/update.json)" == '{}' ]] || fail "the app for Windows gets no updates"
echo "2 corsair-windows-2-b.tar.gz ${sum//[0-9]/0}" > "$source/index.txt"
echo damaged > "$source/corsair-windows-2-b.tar.gz"
get_windows_app
says "could not be updated"
[[ "$(curl -fksS https://localhost/windows/update.json)" == '{}' ]] || fail "a damaged app for Windows replaced the one before"
docker rm --force corsair_test_source > /dev/null

# An invite link, as the README says to make one.
invite="$(docker compose exec -T corsair_server /app/bin/corsair_server invite)"
grep -Eq '^[0-9a-f]{8}  https://localhost/#/invite/[A-Za-z0-9_-]{43}$' <<< "$invite" || fail "no invite link"
invite_id="$(grep -Eo '^[0-9a-f]{8}  ' <<< "$invite" | tr -d ' ')"
invites="$(docker compose exec -T corsair_server /app/bin/corsair_server invite list)"
grep -q "^$invite_id " <<< "$invites" || fail "invite link not listed"
docker compose exec -T corsair_server /app/bin/corsair_server invite cancel "$invite_id" || fail "invite link not cancelled"

# A link for a forgotten password, as the README says to make one.
reset="$(docker compose exec -T corsair_server /app/bin/corsair_server reset-password red@example.com)"
token="$(grep -Eo '^https://localhost/#/reset/[A-Za-z0-9_-]{43}$' <<< "$reset" | sed 's|.*/||')" || fail "no link for a new password"
curl -fksS --output /dev/null --json "{\"token\": \"$token\", \"password\": \"seven calm harbors\"}" \
  --header 'Sec-Fetch-Site: same-origin' https://localhost/api/v1/auth/invite || fail "the link for a new password does not work"

query() { docker compose exec -T postgres psql -U postgres -d corsair -XAtc "$1"; }
restore() { docker compose run --rm -T backup restore "$@"; }
data() { docker compose exec -T postgres pg_dump -U postgres --data-only --exclude-table-data=matchmaking_queue --restrict-key=x corsair; }
newest() { docker compose exec -T backup sh -c 'cd /backups && ls -t corsair-*.dump | head -1'; }
for table in accounts player_profiles decks matches match_actions; do
  [[ "$(query "SELECT count(*) FROM $table")" != 0 ]] || fail "there is nothing in $table to restore"
done

# Back up while somebody waits for an opponent, lose the decks, and get them back.
waiting() { query 'SELECT count(*) FROM matchmaking_queue WHERE matched_match_id IS NULL'; }
query 'UPDATE matchmaking_queue SET matched_match_id = NULL' > /dev/null
[[ "$(waiting)" != 0 ]] || fail "nobody is waiting for an opponent"
docker compose exec -T backup sh /backup.sh now
file="$(newest)"
refusal="$(restore "$file" 2>&1)" && fail "restored while the server was running"
grep -q "database is in use" <<< "$refusal" || fail "$refusal"
docker compose stop corsair_server
before="$(data | sha256sum)"
query 'SET ROLE corsair; DROP TABLE decks CASCADE; CREATE TABLE newer (id int)' > /dev/null
restore "$file"
restore "$file" --discard # A restored database can be restored again.
[[ "$before" == "$(data | sha256sum)" ]] || fail "the restored data differs"
[[ "$(waiting)" == 0 ]] || fail "players could be matched with somebody who is gone"
docker compose up --detach --no-build --wait --wait-timeout 60

# Lose the whole server, but not the copies that the README asks for.
docker compose cp "backup:/backups/$file" "$kept/$file" 2> /dev/null
install -m 600 secrets/realm_master_key "$kept/realm_master_key"
docker compose down --volumes --timeout 5 2> /dev/null
docker run --rm --volume "$PWD:/here" postgres:16-alpine rm -rf /here/backups
rm -r secrets
./init.sh "$kept/realm_master_key"
cmp secrets/realm_master_key "$kept/realm_master_key" || fail "the master key differs"
mkdir backups
cp "$kept/$file" backups/
touch -d '40 days ago' "backups/$file" # As a copy may be that keeps its time.
restore "$file"
[[ "$before" == "$(data | sha256sum)" ]] || fail "the data on the new server differs"
[[ "$(waiting)" == 0 ]] || fail "players could be matched with somebody from the old server"
docker compose up --detach --no-build --wait --wait-timeout 120
"${player[@]}" check https://localhost "$played" || fail "players miss something on the new server"
sleep 2 # It deletes old backups just after the first new one.
[[ "$(newest)" != "$file" ]] || fail "the new server made no backup"
[[ -e "backups/$file" ]] || fail "the new server deleted the backup that it was restored from"

# The update by itself, with real containers. test_auto_update.py has the cases, also
# with new versions. Here, Git says that there is none, so only new cards go live.
if [[ "${1:-}" != --release ]]; then
  mkdir "$kept/tools"
  printf '#!/bin/sh\n[ "$1" != log ] || echo "%s test"\n' "$(docker compose exec -T caddy cat /windows_app_newest)" > "$kept/tools/git"
  chmod +x "$kept/tools/git"
  update() { PATH="$kept/tools:$PATH" ./auto_update.sh "$@"; }
  stage() { cp "$1" branding/cards.json.new && touch -d '2 minutes ago' branding/cards.json.new; }
  # A match, a room, and somebody in the queue, that were all left open.
  query "UPDATE matches SET status = 'active'; UPDATE rooms SET status = 'waiting'; UPDATE match_actions SET created_at = now();
    INSERT INTO matchmaking_queue (account_id, mode, deck_jsonb, mmr) SELECT p1_account_id, 'casual', p1_deck_jsonb, 1000 FROM matches LIMIT 1
      ON CONFLICT (account_id) DO UPDATE SET matched_match_id = NULL" > /dev/null
  [[ "$(query "SELECT (SELECT count(*) FROM matches) > 0 AND (SELECT count(*) FROM match_actions) > 0")" == t ]] || fail "there is no match to leave open"
  said="$(update status)"
  grep -q "would wait" <<< "$said" || fail "auto_update.sh does not see a match: $said"
  query "UPDATE matches SET started_at = now() - interval '5 hours'; UPDATE match_actions SET created_at = now() - interval '4 hours';
    UPDATE rooms SET created_at = now() - interval '5 hours'; UPDATE matchmaking_queue SET enqueued_at = now() - interval '5 hours'" > /dev/null
  query "UPDATE sessions SET last_used_at = now() - interval '40 minutes'" > /dev/null
  said="$(update status)"
  grep -q "could go live now" <<< "$said" || fail "auto_update.sh does not see that nobody is there: $said"
  sed 's/"OWN-002"/"OWN-003"/' branding/cards.json > "$kept/cards.json"
  stage "$kept/cards.json"
  query 'UPDATE sessions SET last_used_at = now()' > /dev/null
  exec 8<> /dev/tcp/127.0.0.1/443 # Somebody has it open.
  update run
  [[ -e branding/cards.json.new ]] || fail "it restarted while somebody was there"
  exec 8>&-
  query "UPDATE sessions SET last_used_at = now() - interval '40 minutes'" > /dev/null
  update run
  grep -q '"OWN-003"' branding/cards.json || fail "the new cards are not live"
  echo '{' > "$kept/cards.json"
  stage "$kept/cards.json"
  ! update run || fail "it says nothing about cards that the server refuses"
  grep -q '"OWN-003"' branding/cards.json || fail "the cards from before are not back"
  docker compose up --detach --no-build --wait --wait-timeout 60
fi

# More old backups than BACKUP_KEEP_DAYS, 14, do go.
docker compose exec -T backup sh -c 'cd /backups && for n in $(seq 10 40); do
  touch -d "@$(($(date +%s) - (n + 20) * 86400))" "corsair-old-$n.dump"; done
  find . -name "corsair-2*.dump" -mmin -1440 -delete'
docker compose restart backup
docker compose up --detach --no-build --wait --wait-timeout 60 backup
sleep 2
left="$(docker compose exec -T backup sh -c 'ls /backups/*.dump | wc -l')"
[[ "$left" == 14 ]] || fail "$left backups are left, not the 14 newest"
# Also if the newest backup is not from `daily`.
docker compose exec -T backup sh -c 'cd /backups && touch -d "@$(($(date +%s) - 90 * 86400))" corsair-old-41.dump'
docker compose restart backup
sleep 5
left="$(docker compose exec -T backup sh -c 'ls /backups/*.dump | wc -l')"
[[ "$left" == 14 ]] || fail "$left backups are left after a backup by hand, not the 14 newest"
echo "DEPLOY_OK: installed, played, and restored a backup, also on a new server"
