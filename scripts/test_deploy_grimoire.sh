#!/usr/bin/env bash
# Installs Grimoire from deploy/grimoire as its README says, writes notes in a
# real browser, and restores a backup, also on a new server. Needs Docker, Node
# with Playwright, and ports 80 and 443. Everything it creates is gone afterwards.
#
#   ./scripts/test_deploy_grimoire.sh [--no-build]
#   ./scripts/test_deploy_grimoire.sh --release <folder>
#
# The second one tests an unpacked release (scripts/release_bundle.py) instead of
# deploy/grimoire. Its images have to be on this computer already.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
folder="$root/deploy/grimoire"
[[ "${1:-}" != --release ]] || folder="${2:?--release needs a folder}"
cd "$folder" # Anywhere with --release, so scripts are at $root, not at ../../scripts.

fail() { echo "DEPLOY_FAILED: $*" >&2; exit 1; }

# These would belong to a real installation, which this must not touch.
for path in .env secrets backups; do
  [[ ! -e "$path" ]] || fail "$folder/$path is already there"
done
export COMPOSE_PROJECT_NAME=grimoire_test
export DOMAIN=localhost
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
  docker compose down --volumes --timeout 5 > /dev/null 2>&1 || true
  # Docker made the backup folder, so it belongs to root.
  docker run --rm --volume "$PWD:/here" postgres:16-alpine rm -rf /here/backups || true
  rm -rf .env secrets "$local_ports" "$kept"
}
trap clean_up EXIT
trap 'echo "DEPLOY_FAILED: line $LINENO" >&2' ERR

# Without Docker, so that a mistake in it shows first.
node "$root/scripts/test_offline_worker.mjs"

./init.sh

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

notes=(node "$root/scripts/write_grimoire_notes.mjs")
token="$(docker compose logs grimoire_server | grep -o '/setup/[A-Za-z0-9_-]*' | tail -1 | cut -d/ -f3)"
recovery_key="$("${notes[@]}" write https://localhost "$token")"

# The commands for other accounts, as the README lists them.
host() { docker compose exec -T grimoire_server /app/bin/grimoire_server "$@"; }
link='https://localhost/#/invite/[A-Za-z0-9_-]{43}'
grep -Eq "$link" <<< "$(host invite guest@example.com)" || fail "no invite link"
again="$(host invite guest@example.com 2>&1)" && fail "invited the same person twice"
grep -q "has an account already" <<< "$again" || fail "$again"
grep -Eq "$link" <<< "$(host reset-password guest@example.com)" || fail "no link for a new password"
gone="$(host delete-vault guest@example.com 2>&1)" && fail "deleted notes that were never there"
grep -q "There is no vault" <<< "$gone" || fail "$gone"

query() { docker compose exec -T postgres psql -U postgres -d grimoire -XAtc "$1"; }
restore() { docker compose run --rm -T backup restore "$@"; }
data() { docker compose exec -T postgres pg_dump -U postgres --data-only --restrict-key=x grimoire; }
newest() { docker compose exec -T backup sh -c 'cd /backups && ls -t grimoire-*.dump | head -1'; }
for table in accounts vaults vault_blobs; do
  [[ "$(query "SELECT count(*) FROM $table")" != 0 ]] || fail "there is nothing in $table to restore"
done

# Back up, lose the notes, and get them back.
docker compose exec -T backup sh /backup.sh now
file="$(newest)"
refusal="$(restore "$file" 2>&1)" && fail "restored while the server was running"
grep -q "database is in use" <<< "$refusal" || fail "$refusal"
docker compose stop grimoire_server
before="$(data | sha256sum)"
query 'SET ROLE grimoire; DROP TABLE vault_blobs CASCADE; CREATE TABLE newer (id int)' > /dev/null
restore "$file"
restore "$file" --discard # A restored database can be restored again.
[[ "$before" == "$(data | sha256sum)" ]] || fail "the restored data differs"
docker compose up --detach --no-build --wait --wait-timeout 60

# Lose the whole server, but not the copy that the README asks for.
docker compose cp "backup:/backups/$file" "$kept/$file" 2> /dev/null
docker compose down --volumes --timeout 5 2> /dev/null
docker run --rm --volume "$PWD:/here" postgres:16-alpine rm -rf /here/backups
rm -r secrets
./init.sh
mkdir backups
cp "$kept/$file" backups/
touch -d '40 days ago' "backups/$file" # As a copy may be that keeps its time.
restore "$file"
[[ "$before" == "$(data | sha256sum)" ]] || fail "the data on the new server differs"
docker compose up --detach --no-build --wait --wait-timeout 120
"${notes[@]}" check https://localhost "$recovery_key" || fail "notes are missing on the new server"
sleep 2 # It deletes old backups just after the first new one.
[[ "$(newest)" != "$file" ]] || fail "the new server made no backup"
[[ -e "backups/$file" ]] || fail "the new server deleted the backup that it was restored from"

# More old backups than BACKUP_KEEP_DAYS, 14, do go.
docker compose exec -T backup sh -c 'cd /backups && for n in $(seq 10 40); do
  touch -d "@$(($(date +%s) - (n + 20) * 86400))" "grimoire-old-$n.dump"; done
  find . -name "grimoire-2*.dump" -mmin -1440 -delete'
docker compose restart backup
docker compose up --detach --no-build --wait --wait-timeout 60 backup
sleep 2
left="$(docker compose exec -T backup sh -c 'ls /backups/*.dump | wc -l')"
[[ "$left" == 14 ]] || fail "$left backups are left, not the 14 newest"
echo "DEPLOY_OK: installed, wrote notes, and restored a backup, also on a new server"
