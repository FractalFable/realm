#!/bin/sh
# Installs @APP@ @VERSION@ on this server, or updates it to this version.
#
#   sh install.sh [--domain <domain>] [--time-zone <zone>] [--folder <folder>]
#
# Asks for what is missing. An installation that is here already is found by
# itself, also one from a copy of the repository: it stays in its folder, with its
# database, passwords, settings and backups, and is backed up first.
#
#   --domain      The address that people will open, such as example.com. With
#                 `localhost`, only this computer can open it.
#   --time-zone   Such as Europe/London. Tavern needs it for takeaway and
#                 reservations. It can be set later, in .env.
#   --folder      Where to install. Without it: the folder of the installation
#                 that is here, or else a new folder in your home folder.
#   --no-link     Do not show the link for the first account, but how to get it.
#   --no-backup   Update even if the database cannot be backed up.
#   --overwrite   Update even if somebody changed the files that come with it, or
#                 if that cannot be told. What it replaces goes to .previous/.
#
# scripts/release_bundle.py fills in the four values below for each release.
set -eu

app='@APP@'
version='@VERSION@'
address='@ADDRESS@'
checksum='@CHECKSUM@'

say() { printf '%s\n' "$*"; }
stop() { printf 'Stopped: %s\n' "$*" >&2; exit 1; }

# Also works in `curl ... | sh`, where the script itself is the input.
can_ask() { (: < /dev/tty) 2> /dev/null; }
ask() {
  printf '%s ' "$1" > /dev/tty
  IFS= read -r answer < /dev/tty || answer=
}

# --- The steps, in order ------------------------------------------------------

read_options() {
  domain= zone= folder= link=yes backup=yes overwrite=
  while [ $# -gt 0 ]; do
    case "$1" in
      --domain | --time-zone | --folder)
        [ -n "${2:-}" ] || stop "$1 needs a value."
        case "$1" in --domain) domain="$2" ;; --time-zone) zone="$2" ;; *) folder="$2" ;; esac
        shift
        ;;
      --no-link) link= ;;
      --no-backup) backup= ;;
      --overwrite) overwrite=yes ;;
      *) stop "there is no option $1. The first lines of the script list them." ;;
    esac
    shift
  done
}

check_tools() {
  for tool in docker curl tar sha256sum; do
    command -v "$tool" > /dev/null || stop "this needs $tool. For Docker, see https://docs.docker.com/engine/install/"
  done
  engine="$(docker version --format '{{.Server.Version}}' 2> /dev/null)" \
    || stop "Docker does not run, or you may not use it. Start it, or run this with sudo."
  [ "${engine%%.*}" -ge 27 ] 2> /dev/null || stop "this needs Docker 27 or newer, and here is $engine."
  docker compose version > /dev/null 2>&1 || stop "this needs Docker Compose, the package docker-compose-plugin."
}

# Sets `folder`, and `is_new` if there is nothing in it to keep.
find_installation() {
  # Docker knows from which folder the containers were started, also while they are stopped.
  id="$(docker ps --all --quiet --filter "label=com.docker.compose.project=$app" | head -n 1)"
  here=
  [ -z "$id" ] || here="$(docker inspect --format '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$id")"
  [ -n "$folder" ] || folder="${here:-$HOME/$app}"
  case "$folder" in /*) ;; *) folder="$PWD/$folder" ;; esac
  # Another folder has other passwords, which do not open this database.
  if [ -n "$here" ] && [ -d "$here" ] && [ "$(cd "$here" && pwd -P)" != "$(cd "$folder" 2> /dev/null && pwd -P)" ]; then
    stop "$app on this server belongs to $here, not to $folder. Leave out --folder."
  fi
  case "$folder" in *\'*) stop "the name of the folder must not have a ' in it." ;; esac

  has_data="$(docker volume ls --quiet --filter "name=^${app}_postgres_data\$")"
  is_new=
  # This script did not get to the end of installing here.
  is_unfinished=
  [ ! -e "$folder/.installing" ] || is_unfinished=yes
  if [ -n "$is_unfinished" ] && [ -z "$has_data" ]; then
    is_new=yes # There was never a database, so nothing uses its passwords.
  elif [ ! -e "$folder/secrets" ]; then
    [ -z "$has_data" ] \
      || stop "there is a database of $app on this server, but not its passwords, which would be in $folder/secrets. Say where it was installed: --folder <the folder that has secrets/>"
    [ ! -d "$folder" ] || [ -z "$(ls -A "$folder")" ] \
      || stop "$folder is not empty, and there is no $app in it. Choose another one with --folder."
    is_new=yes
  fi
}

# A failed update counts as finished once somebody got the new version to run by
# hand. What was there before it is then no longer what to go back to.
settle() ( # In a shell of its own, so that the script stays in its folder.
  [ -e "$folder/.updating" ] || exit 0
  cd "$folder"
  ids="$(docker compose ps --all --quiet)"
  # Not split by accident: these are plain hexadecimal numbers.
  if [ -n "$ids" ] \
    && [ "$(docker inspect --format '{{.State.Health.Status}}' $ids 2> /dev/null | sort -u)" = healthy ] \
    && [ "$(docker inspect --format '{{.Config.Image}}' $ids | sort -u)" = "$(docker compose config --images | sort -u)" ]; then
    rm -f .updating
  fi
)

# What somebody changed would be lost, also in the code of their own copy.
check_changes() {
  [ -z "$overwrite" ] || return 0
  # The last update stopped halfway, after this check.
  [ ! -e "$folder/.updating" ] || return 0
  if [ -e "$folder/SHA256SUMS" ]; then
    changed="$(cd "$folder" && sha256sum --check --quiet SHA256SUMS 2> /dev/null)" && return 0
  else
    copy() { git -c safe.directory='*' -C "$folder" "$@" 2> /dev/null; }
    changed="$(copy status --porcelain --untracked-files=no)" \
      || stop "cannot tell whether somebody changed $app in $folder, because it is no git clone, or git is missing. If you changed nothing, add --overwrite."
    if [ -z "$changed" ]; then
      # The repository that this release comes from, or a fork with code of its own?
      source="$(say "${address%/releases/*}" | sed 's|.*/\([^/]*/[^/]*\)$|\1|' | tr '[:upper:]' '[:lower:]')"
      for remote in $(copy remote); do
        url="$(copy remote get-url "$remote" | sed 's|/$||; s|\.git$||' | tr '[:upper:]' '[:lower:]')"
        case "$url" in
          *[/:]"$source") [ -z "$(copy branch --remotes --contains HEAD --list "$remote/*")" ] || return 0 ;;
        esac
      done
      changed="commits that are not in ${address%/releases/*}"
    fi
  fi
  say "$changed" >&2
  stop "there are changes of your own in $folder, which the ready-made version does not have. Move what is in compose.yaml to compose.override.yaml. Then add --overwrite."
}

ask_owner() {
  if command -v ss > /dev/null; then
    taken="$(ss -Htln '( sport = :80 or sport = :443 )')"
    [ -z "$taken" ] || stop "another program uses port 80 or 443, and $app needs both. To see which: sudo ss -tlnp"
  fi
  if [ -z "$domain" ]; then
    can_ask || stop "say which domain: --domain example.com"
    ask "Domain that people will open, such as $app.example.com:"
    domain="$answer"
    [ -n "$domain" ] || stop "there is no address for $app without a domain."
  fi
  if [ "$app" = tavern ] && [ -z "$zone" ] && can_ask; then
    ask "Time zone, such as Europe/London (empty: set it later):"
    zone="$answer"
  fi
}

# Nothing that gets through here means something to sed or to .env.
check_values() {
  case "$domain" in *[!A-Za-z0-9.-]* | .* | -* | *. | *-) stop "'$domain' is not a domain. Write it without https:// and without a path." ;;
  esac
  if [ "$app" = tavern ]; then
    case "$zone" in *[!A-Za-z0-9_+/-]*) stop "'$zone' is not a time zone such as Europe/London." ;; esac
    if [ -n "$zone" ] && [ -d /usr/share/zoneinfo ] && [ ! -f "/usr/share/zoneinfo/$zone" ]; then
      stop "there is no time zone '$zone'. They are written like Europe/London."
    fi
  elif [ -n "$zone" ]; then
    stop "$app has no time zone."
  fi
  if [ -n "$domain" ] && [ "$domain" != localhost ] && ! getent hosts "$domain" > /dev/null; then
    stop "$domain has no address yet. Point its DNS at this server, wait until it answers, and run this again. Without that, there is no certificate."
  fi
}

# Puts what the owner said into the settings, and leaves the rest as it is.
write_settings() { # <file to start from>
  cp "$1" "$work/env"
  [ -z "$domain" ] || sed -i "s|^DOMAIN=.*|DOMAIN=$domain|" "$work/env"
  [ -z "$zone" ] || sed -i "s|^TIME_ZONE=.*|TIME_ZONE=$zone|" "$work/env"
  # As .env.example says, Docker needs to know when the server has no IPv6.
  [ -e /proc/sys/net/ipv6 ] || sed -i 's|^IPV6=.*|IPV6=false|' "$work/env"
  cat "$work/env" > .env
}

# Everything, before anything changes.
download() {
  archive="$(dirname "$0")/$app-$version.tar.gz"
  if [ ! -f "$archive" ]; then
    archive="$work/release.tar.gz"
    say "Downloading $app $version"
    curl --fail --silent --show-error --location --proto '=https' --output "$archive" "$address" \
      || stop "could not download $address"
  fi
  [ "$(sha256sum < "$archive" | cut -d ' ' -f 1)" = "$checksum" ] \
    || stop "the download is damaged, or is not the file that belongs to this script. Nothing was changed."
  tar -xzf "$archive" -C "$work" --no-same-owner
  new="$work/$app-$version"
  if [ -n "$is_new" ]; then
    set -- env "DOMAIN=$domain" docker compose --project-directory "$new"
  else
    set -- docker compose --project-directory "$folder" --file "$new/compose.yaml"
  fi
  "$@" pull --policy missing || stop "could not download the containers. Nothing was changed."
  "$@" pull postgres || stop "could not download the database. Nothing was changed."
}

query() { docker compose exec -T postgres psql -U postgres -d "$app" -XAtc "$1"; }

# An older server would run on a database that it does not know.
check_database() {
  how="Start it first: cd '$folder' && docker compose up --detach --wait postgres backup"
  known="$(query "SELECT to_regclass('schema_migrations')" 2> /dev/null)" \
    || stop "the database of $app does not answer, so nothing was updated. $how"
  [ -n "$known" ] || return 0
  query 'SELECT file_name FROM schema_migrations' > "$work/applied"
  newer="$(grep -vxF -f "$new/MIGRATIONS" "$work/applied" || true)"
  [ -z "$newer" ] || stop "what runs here is newer than $app $version, so nothing was changed. Take a newer release."
}

back_up() {
  dump=
  [ -n "$backup" ] || return 0
  say "Backing up"
  saved="$(docker compose exec -T backup sh /backup.sh now)" || stop "the backup did not work, so nothing was updated. $how. To update without a backup, add --no-backup."
  dump="$(say "$saved" | sed -n 's/^Saved \(.*\.dump\)\.$/\1/p')"
}

# Each file is replaced in one go, and the ones that say what is here come last.
put_files() {
  rm -rf "$folder/.new"
  mkdir "$folder/.new"
  cp -p "$new"/* "$new"/.[!.]* "$folder/.new/"
  for name in $(ls -A "$new" | grep -vx -e VERSION -e SHA256SUMS) VERSION SHA256SUMS; do
    mv -f "$folder/.new/$name" "$folder/$name"
  done
  rmdir "$folder/.new"
}

# Keeps the files from before, with how to go back to them. Nothing in
# .previous/ is ever replaced.
keep_files() {
  same=yes
  for name in $(ls -A "$new"); do
    cmp -s "$new/$name" "$folder/$name" || same=
  done
  # So the version from before the first try stays the one to go back to.
  previous="$(cat "$folder/.updating" 2> /dev/null || true)"
  [ -z "$same" ] || return 0
  kept=".previous/$(date -u +%Y-%m-%dT%H%M%SZ)"
  mkdir -p "$folder/.previous"
  mkdir "$folder/$kept"
  for name in $(ls -A "$new"); do
    [ ! -f "$folder/$name" ] || cp -p "$folder/$name" "$folder/$kept/$name"
  done
  [ -z "$previous" ] || return 0
  previous="$kept"
  {
    cat << EOF
To go back to the version from before this update, and to its data, run this. If
one step fails, the ones after it do not run.

  cd '$folder' &&
  docker compose stop ${app}_server &&
  docker compose run --rm backup restore '${dump:-<a backup from before the update>}' &&
  rm -f VERSION SHA256SUMS MIGRATIONS .updating &&
  find $kept -type f ! -name GO_BACK.txt -exec cp -p -t . {} + &&
  docker compose up --detach --wait --force-recreate

Everything entered since that backup is then missing. The backup is deleted
after as many days as BACKUP_KEEP_DAYS in .env says, so copy it to keep it.
EOF
    [ "$app" != grimoire ] || cat << 'EOF'

Passwords, passphrases and recovery keys that somebody changed since the backup
are then the old ones again.
EOF
    [ "$app" != tavern ] || cat << 'EOF'

Bills that were open at the time of the backup are then open again, even if guests
have paid since. Look in the till and at the payment service before you take money
for them. A version from before December 2026 may send a receipt for such a bill
by itself once it is paid. If the till has that sale already, turn the till's
receipts off in the staff app until the bill is closed.
EOF
  } > "$folder/$kept/GO_BACK.txt"
}

start() {
  say "Starting $app $version"
  docker compose up --detach --wait --force-recreate && return
  say "To see why: cd $folder && docker compose ps && docker compose logs --tail 40" >&2
  [ -z "$previous" ] || say "To go back to the version from before: $folder/$previous/GO_BACK.txt" >&2
  stop "$app $version did not start. You can run this again."
}

install_new() {
  mkdir -p "$folder"
  : > "$folder/.installing"
  put_files
  cd "$folder"
  if [ -e secrets ]; then
    # Of a try that did not get as far as a database. A key is never deleted.
    kept=".previous/$(date -u +%Y-%m-%dT%H%M%SZ)"
    mkdir -p "$kept"
    mv secrets "$kept/"
    [ ! -e .env ] || cp -p .env "$kept/.env"
  fi
  write_settings .env.example
  ./init.sh > /dev/null
  start
}

update() {
  cd "$folder"
  check_database
  back_up
  keep_files
  [ -n "$same" ] || say "$previous" > .updating
  put_files
  [ -z "$domain$zone" ] || write_settings .env
  start
  rm -f .updating
}

report_new() {
  domain="$(sed -n 's/^DOMAIN=//p' .env | tail -n 1)"
  say ""
  say "$app $version runs at https://$domain/ and is installed in $folder"
  [ ! -e secrets/realm_master_key ] \
    || say "Copy $folder/secrets/realm_master_key to a safe place, apart from the backups in $folder/backups."
  # What the link makes of whoever opens it. Corsair has no page for admins.
  case "$app" in
    tavern) become="become the admin" ;;
    grimoire) become="create the first account" ;;
    *) return 0 ;;
  esac
  get_link="docker compose logs ${app}_server | grep -o 'https://.*/setup/.*' | tail -n 1"
  # Whoever opens it first gets that account, so it does not belong in a log file.
  if [ -n "$link" ] && [ -t 1 ]; then
    say "Open this link within an hour to $become. It works once:"
    sh -c "$get_link"
  else
    say "To get the link to $become, which works once and within an hour:"
    say "  cd $folder && $get_link"
  fi
}

main() {
  read_options "$@"
  previous= same=
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  trap 'exit 1' HUP INT TERM
  check_tools
  find_installation
  if [ -n "$is_new" ]; then
    ask_owner
    check_values
    download
    install_new
  else
    [ -e "$folder/.env" ] || stop "$folder/.env is missing. Put yours back, or copy .env.example to it and set DOMAIN."
    [ -z "$domain$zone" ] || [ -n "$is_unfinished" ] || stop "$app is in $folder already. Change its domain or time zone in $folder/.env."
    [ -z "$domain$zone" ] || check_values
    settle
    check_changes
    download
    update
  fi
  if [ -n "$is_new$is_unfinished" ]; then
    rm -f .installing
    report_new
  else
    say ""
    say "$app is now version $version, in $folder"
    [ -z "$previous" ] || say "To go back to the version from before: $folder/$previous/GO_BACK.txt"
  fi
}

# Down here, so that a download that breaks off runs nothing, and with no input,
# so that nothing swallows the rest of the script in `curl ... | sh`.
main "$@" < /dev/null
