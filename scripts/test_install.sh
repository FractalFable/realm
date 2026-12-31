#!/usr/bin/env bash
# Runs a release's install.sh as an owner does: switches a server over from a copy
# of the repository, updates it, and installs on an empty one. The images have to
# be on this computer already. Needs Docker, git, and ports 80 and 443. Everything
# it creates is gone afterwards.
#
#   ./scripts/test_install.sh <app> <version> <folder with install.sh and the archive>
set -euo pipefail
app="$1" version="$2" release="$3"
root="$(cd "$(dirname "$0")/.." && pwd)"
fail() { echo "INSTALL_FAILED: $*" >&2; exit 1; }

# This uses the names of a real installation, because the script looks for them.
[[ -z "$(docker volume ls --quiet --filter "name=^${app}_")$(docker ps --all --quiet --filter "label=com.docker.compose.project=$app")" ]] \
  || fail "$app is installed on this computer"
# What `docker compose build` calls its images.
built=("$app-caddy" "$app-${app}_server")
[[ "$app" != corsair ]] || built+=("$app-windows_app") # The same as Caddy's, for another service.
[[ -z "$(docker images --quiet "${built[0]}")$(docker images --quiet "${built[1]}")" ]] \
  || fail "$app was built on this computer"

work="$(mktemp -d)"
clean_up() {
  local status=$?
  cd /
  ((status == 0)) || docker compose --project-name "$app" logs --tail 40 >&2 || true
  docker ps --all --quiet --filter "label=com.docker.compose.project=$app" | xargs --no-run-if-empty docker rm --force --volumes > /dev/null
  docker volume ls --quiet --filter "label=com.docker.compose.project=$app" | xargs --no-run-if-empty docker volume rm > /dev/null
  docker network ls --quiet --filter "label=com.docker.compose.project=$app" | xargs --no-run-if-empty docker network rm > /dev/null
  docker image rm "${built[@]}" > /dev/null 2>&1 || true
  # Docker made the backup folders, so they belong to root.
  docker run --rm --volume "$work:/work" postgres:16-alpine sh -c 'rm -rf /work/*' || true
  rm -rf "$work"
}
trap clean_up EXIT
trap 'echo "INSTALL_FAILED: line $LINENO" >&2' ERR

export HOME="$work/home"
mkdir "$HOME"

# As in test_deploy.sh: GitHub's own proxy may have port 443 of 127.0.0.2, so all
# addresses at once are not always free there. For everything below, `docker compose`
# opens the ports only on 127.0.0.1, and `ss` does not show that proxy.
ports="$work/ports.yaml"
echo 'services: { caddy: { ports: !override ["127.0.0.1:80:80", "127.0.0.1:443:443", "127.0.0.1:443:443/udp"] } }' > "$ports"
mkdir "$work/bin"
cat > "$work/bin/docker" << EOF
#!/bin/sh
case " \$* " in *" --project-directory "*) ;; *)
  if [ "\$1" = compose ] && [ -e compose.yaml ]; then
    COMPOSE_FILE="compose.yaml:\$([ ! -e compose.override.yaml ] || echo compose.override.yaml:)$ports"
    export COMPOSE_FILE
  fi ;;
esac
exec "$(command -v docker)" "\$@"
EOF
if command -v ss > /dev/null; then
  cat > "$work/bin/ss" << EOF
#!/bin/sh
found="\$("$(command -v ss)" "\$@")" || exit
echo "\$found" | grep -vF 127.0.0.2:443 | grep . || true
EOF
fi
chmod +x "$work/bin"/*
export PATH="$work/bin:$PATH"

install() { sh "$release/install.sh" "$@" < /dev/null; }
refused() { # <words that it has to say> <options>
  local wanted="$1" said
  shift
  said="$(install "$@" 2>&1)" && fail "it should have refused: $wanted"
  grep -qF -- "$wanted" <<< "$said" || fail "it did not say '$wanted', but: $said"
}
query() { docker compose exec -T postgres psql -U postgres -d "$app" -XAtc "$1"; }
uses_release() {
  local image
  image="$(docker compose ps --format '{{.Image}}' "${app}_server")"
  [[ "$image" == *"/$app-server:$version" ]] || fail "the server runs $image"
}
answers() { curl -fksS https://localhost/api/v1/bootstrap > /dev/null || fail "$app does not answer"; }

# --- A server that runs a copy of the repository ---

git clone --quiet --no-hardlinks "$root" "$work/realm"
git -C "$work/realm" config user.email test@example.com
git -C "$work/realm" config user.name Test
git -C "$work/realm" update-ref refs/remotes/origin/develop HEAD # CI checks out no branch.
upstream="$(sed -n "s|^address='\(.*\)/releases/.*|\1|p" "$release/install.sh")"
git -C "$work/realm" remote set-url origin "$upstream.git"
cd "$work/realm/deploy/$app"
released() { docker images --format '{{.Repository}}:{{.Tag}}' | grep "/$app-$1:$version\$" | head -1; }
docker tag "$(released caddy)" "${built[0]}"
docker tag "$(released server)" "${built[1]}"
[[ "$app" != corsair ]] || docker tag "${built[0]}" "${built[2]}"
./init.sh
sed -i 's/^DOMAIN=.*/DOMAIN=localhost/; s/^BACKUP_KEEP_DAYS=.*/BACKUP_KEEP_DAYS=21/' .env
[[ -e /proc/sys/net/ipv6 ]] || sed -i 's/^IPV6=.*/IPV6=false/' .env
docker compose up --detach --no-build --wait --wait-timeout 120
query 'SET ROLE '"$app"'; CREATE TABLE kept (note text); INSERT INTO kept VALUES ($$still here$$)' > /dev/null
settings="$(sha256sum .env secrets/*)"

echo '# mine' >> compose.yaml
refused "there are changes of your own"
git commit --quiet --all --message mine
refused "commits that are not in $upstream"
git reset --quiet --hard HEAD~1
git remote set-url origin git@example.com:somebody/fork.git
refused "commits that are not in $upstream"
git remote set-url origin "$upstream.git"
mkdir -p "$work/other/secrets"
refused "belongs to $PWD" --folder "$work/other"
mv "$work/realm/.git" "$work/git"
refused "cannot tell whether somebody changed"
mv "$work/git" "$work/realm/.git"
refused "is in $PWD already" --domain other.example.com
query "INSERT INTO schema_migrations VALUES ('$app', 9999, '9999_later.sql', '')" > /dev/null
refused "newer than $app $version"
query 'DELETE FROM schema_migrations WHERE version = 9999' > /dev/null
docker compose stop backup 2> /dev/null
refused "the backup did not work, so nothing was updated"
docker compose stop postgres 2> /dev/null
refused "does not answer, so nothing was updated" --no-backup
[[ ! -e VERSION && ! -e .previous && ! -e .updating ]] || fail "a refused update left files behind"
docker compose up --detach --no-build --wait 2> /dev/null

is_kept() {
  [[ "$(query 'SELECT note FROM kept')" == "still here" ]] || fail "the data is gone"
  [[ "$(sha256sum .env secrets/*)" == "$settings" ]] || fail "the passwords or settings changed"
}
backups() { docker compose exec -T backup sh -c 'ls /backups/*.dump | wc -l'; }
before="$(backups)"
sleep 1 # The name of a backup has its second.

# The new version does not start, so the owner runs it again, and then once more.
broken='services: { caddy: { healthcheck: { test: [CMD, "false"], retries: 1, start_period: 0s, interval: 1s } } }'
echo "$broken" > compose.override.yaml
refused "did not start"
[[ -s .updating ]] || fail "it forgot that the update did not finish"
first="$(cat .updating)"
rm compose.override.yaml
# The containers of the old version run and are healthy, but that is not the new one.
DOMAIN=localhost docker compose --file "$first/compose.yaml" --file "$ports" --project-directory . up --detach --no-build --wait 2> /dev/null
echo 'services: { caddy: { image: "example.invalid/none:1" } }' > compose.override.yaml
refused "$first/GO_BACK.txt"
rm compose.override.yaml
touch -d '9 days ago' .updating
sleep 1
(cd "$release" && cat install.sh | sh) # As `curl ... | sh` does.
uses_release
answers
is_kept
(($(backups) >= before + 2)) || fail "there is no backup from before the update"
[[ ! -e .updating && ! -e .new ]] || fail "the update left something behind"
[[ "$(ls .previous)" == "${first#.previous/}" ]] || fail "it kept more or less than the files from before"
grep -q 'build:' "$first/compose.yaml" || fail "the files from before are gone"

# And back, as it says.
query 'DROP TABLE kept' > /dev/null
[[ "$app" != tavern ]] || grep -q "Look in the till" "$first/GO_BACK.txt" || fail "it does not warn of double receipts"
[[ "$app" != grimoire ]] || grep -q "recovery keys" "$first/GO_BACK.txt" || fail "it does not warn of old passphrases"
sed -n 's/^  //p' "$first/GO_BACK.txt" > "$work/go_back.sh"
docker compose stop backup 2> /dev/null # So that it has to work without it.
bash "$work/go_back.sh"
is_kept
[[ "$(docker compose ps --format '{{.Image}}' "${app}_server")" == "${built[1]}" ]] || fail "it did not go back"
[[ -z "$(git status --porcelain --untracked-files=no)" ]] || fail "the copy of the repository is not as it was"

# --- A server that runs a release ---

# The update fails, but the owner gets it to run: later it is not what to go back to.
sleep 1
echo "$broken" > compose.override.yaml
refused "did not start"
rm compose.override.yaml
docker compose up --detach --wait 2> /dev/null
kept="$(ls .previous | wc -l)"
said="$(install)"
! grep -q GO_BACK <<< "$said" || fail "it goes back to before the version that runs"
uses_release
install > /dev/null # The same version again changes nothing.
is_kept
[[ "$(ls .previous | wc -l)" == "$kept" ]] || fail "the same version again kept files"
echo '# mine' >> compose.yaml
refused "compose.yaml: FAILED"
install --overwrite > /dev/null
! grep -q '# mine' compose.yaml || fail "--overwrite kept the old file"
grep -rq '# mine' .previous || fail "the owner's changes are gone"

docker compose down --timeout 5 2> /dev/null
refused "there is a database of $app on this server" # Its folder is unknown now.
docker compose down --volumes 2> /dev/null

# --- An empty server ---

refused "say which domain"
refused "is not a domain" --domain https://example.com
refused "is not a domain" --domain $'localhost\n|e id'
refused "has no address yet" --domain nothing.invalid
cp -r "$release" "$work/damaged"
echo >> "$work/damaged/$app-$version.tar.gz"
said="$(sh "$work/damaged/install.sh" --domain localhost < /dev/null 2>&1)" && fail "it took a damaged file"
grep -q "download is damaged" <<< "$said" || fail "$said"
[[ ! -e "$HOME/$app" ]] || fail "a refused installation left files behind"

options=(--domain localhost)
[[ "$app" != tavern ]] || options+=(--time-zone Europe/London)
# The first try stops before there is a database, and the second one after that.
mkdir -p "$HOME/$app/secrets"
echo old > "$HOME/$app/secrets/realm_master_key"
touch "$HOME/$app/.installing"
echo "$broken" > "$HOME/$app/compose.override.yaml"
refused "did not start" "${options[@]}"
rm "$HOME/$app/compose.override.yaml"
grep -rqx old "$HOME/$app/.previous" || fail "it deleted a master key"
said="$(install "${options[@]}")" # The very same command again.
cd "$HOME/$app"
[[ ! -e .installing ]] || fail "it does not know that it is installed"
uses_release
answers
grep -qx 'DOMAIN=localhost' .env || fail "the domain is not in .env"
if [[ "$app" == tavern ]]; then
  grep -qx 'TIME_ZONE=Europe/London' .env || fail "the time zone is not in .env"
fi
if [[ "$app" != corsair ]]; then
  # Nobody is at a terminal here, so the link must not end up in a log.
  ! grep -q '/setup/[A-Za-z0-9_-]\{20\}' <<< "$said" || fail "it showed the link for the first account"
  command="$(sed -n 's/^  \(cd .*\)$/\1/p' <<< "$said")"
  bash -c "$command" | grep -Eq '^https://localhost/(staff/)?#/setup/[A-Za-z0-9_-]{20,}$' || fail "the command does not show the link"
fi
echo "INSTALL_OK: switched over from a copy of the repository, updated, and installed $app $version"
