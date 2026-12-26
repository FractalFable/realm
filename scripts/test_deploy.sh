#!/usr/bin/env bash
# Installs Tavern from deploy/tavern as its README says, orders something in a
# real browser, and restores a backup, also on a new server. Needs Docker, Node
# with Playwright, and ports 80 and 443. Everything it creates is gone afterwards.
#
#   ./scripts/test_deploy.sh [--no-build]
#   ./scripts/test_deploy.sh --release <folder>
#
# The second one tests an unpacked release (scripts/release_bundle.py) instead of
# deploy/tavern. Its images have to be on this computer already.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
folder="$root/deploy/tavern"
[[ "${1:-}" != --release ]] || folder="${2:?--release needs a folder}"
cd "$folder"

fail() { echo "DEPLOY_FAILED: $*" >&2; exit 1; }

# These would belong to a real installation, which this must not touch.
for path in .env secrets backups branding import; do
  [[ ! -e "$path" ]] || fail "$folder/$path is already there"
done
export COMPOSE_PROJECT_NAME=tavern_test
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
  rm -rf .env secrets branding import "$local_ports" "$kept"
}
trap clean_up EXIT
trap 'echo "DEPLOY_FAILED: line $LINENO" >&2' ERR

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

# The example venue, with a logo of its own.
mkdir import
cp "$root/apps/tavern_server/example/menu.json" import/
base64 -d > branding/logo.png <<< iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==
python3 - "$root" << 'PY'
import json, sys
venue = json.load(open(f"{sys.argv[1]}/apps/tavern_server/example/example_venue.json"))
venue["branding"]["logoUrl"] = "https://localhost/branding/logo.png"
json.dump(venue, open("import/example_venue.json", "w"))
PY
chmod -R a+rX import branding
server=(docker compose run --rm -T --volume "$PWD/import:/import:ro" tavern_server)
"${server[@]}" import-venue /import/example_venue.json
"${server[@]}" import-menu /import/menu.json

headers="$(curl -sk --head https://localhost/t/unknown)"
for wanted in "^HTTP/2 200" "^content-security-policy: default-src 'none'" "^x-content-type-options: nosniff"; do
  grep -qi "$wanted" <<< "$headers" || fail "no $wanted in: $headers"
done

token="$(docker compose logs tavern_server | grep -o '/setup/[A-Za-z0-9_-]*' | tail -1 | cut -d/ -f3)"
node "$root/scripts/run_order_e2e.mjs" --deployed https://localhost "$token"

# Guests cannot get around the limits by making up an address.
# 4100 is more than two one-minute windows of `readsPerAddress` allow.
codes="$(seq 4100 | xargs -P 20 -I{} curl -sk -o /dev/null -w '%{http_code}\n' \
  -H 'X-Forwarded-For: 192.0.2.{}' https://localhost/api/v1/bootstrap | sort -u)"
grep -q 429 <<< "$codes" || fail "a made-up X-Forwarded-For avoids the rate limit"

# Nobody can keep a request open by sending slowly.
python3 - << 'PY' || fail "a request that never ends stays open"
import socket, ssl
context = ssl._create_unverified_context()
with context.wrap_socket(socket.create_connection(("localhost", 443)), server_hostname="localhost") as client:
    client.settimeout(40)
    client.sendall(b"POST /api/v1/orders HTTP/1.1\r\nHost: localhost\r\n"
                   b"Content-Type: application/json\r\nContent-Length: 10\r\n\r\n{")
    while client.recv(4096):
        pass
PY

# Back up, lose the orders, and get them back.
query() { docker compose exec -T postgres psql -U postgres -d tavern -XAtc "$1"; }
restore() { docker compose run --rm -T backup restore "$@"; }
# Without the times of the last backup and restore, which differ.
data() { docker compose exec -T postgres pg_dump -U postgres --data-only --exclude-table-data='last_*' --restrict-key=x "$@" tavern; }
before="$(data | sha256sum)"
docker compose exec -T backup sh /backup.sh now
[[ "$(query "SELECT made_at > now() - interval '5 minutes' FROM last_backup")" == t ]] || fail "the server does not know of the backup"
file="$(docker compose exec -T backup sh -c 'ls -t /backups/tavern-*.dump | head -1')"
file="${file##*/}"
refusal="$(restore "$file" 2>&1)" && fail "restored while the server was running"
grep -q "database is in use" <<< "$refusal" || fail "$refusal"
docker compose stop tavern_server
query 'SET ROLE tavern; DROP TABLE orders CASCADE; CREATE TABLE newer (id int)' > /dev/null
restore "$file"
restore "$file" --discard # A restored database can be restored again.
after="$(data | sha256sum)"
[[ "$before" == "$after" ]] || fail "the restored data differs"
docker compose up --detach --no-build --wait --wait-timeout 60

# Lose the whole server, but not the copies that the README asks for. One sale
# was still on its way to the till, and one needed an admin.
receipts() { query "SELECT string_agg(status || ' ' || coalesce(problem, '-'), ', ' ORDER BY bill_id) FROM fiscal_receipts"; }
query "WITH b AS (INSERT INTO bills (currency_code, closed_at) VALUES ('EUR', now()), ('EUR', now()) RETURNING id)
  INSERT INTO fiscal_receipts (bill_id, status, problem, next_attempt_at)
  SELECT id, CASE n WHEN 1 THEN 'queued' ELSE 'stopped' END, CASE n WHEN 2 THEN 'articles' END, now() + interval '1 day'
  FROM (SELECT id, row_number() OVER () n FROM b) numbered" > /dev/null
before="$(data --exclude-table-data=fiscal_receipts | sha256sum)"
[[ "$(query 'SELECT count(*) FROM integration_credentials')" != 0 ]] || fail "there is no API key to restore"
[[ "$(query 'SELECT count(*) FROM photos')" != 0 ]] || fail "there is no photo to restore"
docker compose exec -T backup sh /backup.sh now
file="$(docker compose exec -T backup sh -c 'ls -t /backups/tavern-*.dump | head -1')"
file="${file##*/}"
docker compose cp "backup:/backups/$file" "$kept/$file" 2> /dev/null
install -m 600 secrets/realm_master_key "$kept/realm_master_key"
docker compose down --volumes --timeout 5 2> /dev/null
docker run --rm --volume "$PWD:/here" postgres:16-alpine rm -rf /here/backups
rm -r secrets
./init.sh "$kept/realm_master_key"
mkdir backups
cp "$kept/$file" backups/
touch -d '40 days ago' "backups/$file" # As a copy may be that keeps its time.
restore "$file"
after="$(data --exclude-table-data=fiscal_receipts | sha256sum)"
[[ "$before" == "$after" ]] || fail "the data on the new server differs"
[[ "$(query 'SELECT count(*) FROM last_restore')" == 1 ]] || fail "the server does not know of the restore"
docker compose up --detach --no-build --wait --wait-timeout 120
[[ "$(receipts)" == "stopped unclear, stopped unclear" ]] || fail "sales may go to the till twice: $(receipts)"
if docker compose logs tavern_server | grep "cannot be read"; then fail "the API keys do not open"; fi
sleep 2 # It deletes old backups just after the first new one.
[[ -e "backups/$file" ]] || fail "the new server deleted the backup that it was restored from"
status="$(curl -sk -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' -H 'Sec-Fetch-Site: same-origin' \
  --data '{"email":"ana@example.com","password":"kava ob petih"}' https://localhost/api/v1/auth/sign-in)"
[[ "$status" == 200 ]] || fail "staff cannot sign in on the new server: $status"
echo "DEPLOY_OK: installed, ordered, and restored a backup, also on a new server"
