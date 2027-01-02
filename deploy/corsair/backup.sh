#!/bin/sh
# Backs up Corsair's database. Runs in the `backup` service of compose.yaml.
#
#   docker compose exec backup sh /backup.sh now
#   docker compose run --rm backup restore <file name> [--discard]
#
# `daily` is what the service does, and `check` is its health check.
set -eu
umask 077
cd /backups
PGPASSWORD="$(cat /run/secrets/corsair_password)"
export PGPASSWORD

# Writes backup $1. It gets its name only once it is complete and readable.
save() {
  partial=".$1.partial"
  # One chain, because `set -e` does nothing in a function whose result is checked.
  if pg_dump --format=custom --file="$partial" && pg_restore --list "$partial" > /dev/null \
    && sync "$partial" && mv "$partial" "$1"; then
    echo "Saved $1."
  else
    rm -f "$partial"
    echo "BACKUP FAILED" >&2
    return 1
  fi
}

now() { save "corsair-$(date -u +%Y-%m-%dT%H%M%SZ).dump"; }

# Whether there is a daily backup from the last $1 minutes.
is_recent() { [ -n "$(find . -maxdepth 1 -name 'corsair-*.dump' -mmin "-$1")" ]; }

case "${1:-}" in
  now) now ;;

  daily)
    case "$BACKUP_KEEP_DAYS" in
      '' | *[!0-9]* | 0*) echo "BACKUP_KEEP_DAYS must be a whole number from 1." >&2; exit 1 ;;
    esac
    # Looks at the files and not at the clock, so a restart skips no backup.
    while true; do
      # Old backups go only after a new one, so a broken database keeps them. The
      # newest ones stay at any age: a new and still empty server, or one that was
      # off for a month, must not delete what it can be restored from.
      # Backups before an update count, too, so there may never be one from here.
      is_recent 1430 || now || true
      if is_recent 1430; then
        ls -t | grep '\.dump$' | tail -n "+$((BACKUP_KEEP_DAYS + 1))" | while IFS= read -r old; do
          find "./$old" -mmin "+$((BACKUP_KEEP_DAYS * 1440))" -delete
        done
        find . -maxdepth 1 -name '.*.partial' -mmin +1440 -delete
      fi
      sleep 600
    done
    ;;

  check) is_recent 1560 ;;

  restore)
    file="${2:-}"
    case "$file" in
      '' | */*) echo "Name a file in the backup folder:" >&2; ls >&2; exit 1 ;;
    esac
    others="$(psql -XAtc 'SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND pid <> pg_backend_pid() AND usesysid IS NOT NULL AND application_name <> '\''healthcheck'\''')"
    if [ "$others" != 0 ]; then
      echo "The database is in use. Stop the server first: docker compose stop corsair_server" >&2
      exit 1
    fi
    # Complete before anything is dropped: psql would take half a file for all of it.
    sql=".restore-$$.partial"
    trap 'rm -f "$sql"' EXIT
    { echo 'DROP OWNED BY CURRENT_USER;'; pg_restore --no-owner --file=- "$file"; } > "$sql" || exit 1
    # Who waited for an opponent then is no longer there. Without this, the next
    # player would be matched with them. A backup can be older than the table.
    cat >> "$sql" << 'SQL'
DO $$ BEGIN
  IF to_regclass('public.matchmaking_queue') IS NOT NULL THEN
    DELETE FROM public.matchmaking_queue WHERE matched_match_id IS NULL;
  END IF;
END $$;
SQL
    if [ "${3:-}" != --discard ] && ! save "before-restore-$(date -u +%Y-%m-%dT%H%M%SZ).dump"; then
      echo "Nothing was changed. To restore without saving what is there now, add --discard." >&2
      exit 1
    fi
    psql -X --quiet --single-transaction -v ON_ERROR_STOP=1 --file="$sql" > /dev/null
    echo "Restored $file. Now start the server: docker compose up --detach --wait"
    ;;

  *) sed -n '2,8p' "$0" >&2; exit 1 ;;
esac
