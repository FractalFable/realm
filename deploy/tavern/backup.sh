#!/bin/sh
# Backs up Tavern's database. Runs in the `backup` service of compose.yaml.
#
#   docker compose exec backup sh /backup.sh now
#   docker compose run --rm backup restore <file name> [--discard]
#
# `daily` is what the service does, and `check` is its health check.
set -eu
umask 077
cd /backups
PGPASSWORD="$(cat /run/secrets/tavern_password)"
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

now() { save "tavern-$(date -u +%Y-%m-%dT%H%M%SZ).dump"; }

# Tells the server when the newest backup was made, for its page about its health.
# From the files, so that it is right again soon after one is restored or deleted.
tell() {
  newest="$(find . -maxdepth 1 -name 'tavern-????-??-??T??????Z.dump' | sort | tail -n 1)"
  newest="${newest#./tavern-}"
  # A server from before there was such a table has no use for it.
  psql -X --quiet --single-transaction -v ON_ERROR_STOP=1 -v at="${newest%.dump}" > /dev/null << 'SQL' \
    || echo "Could not tell the server about the backup." >&2
SELECT to_regclass('last_backup') IS NOT NULL AS is_known \gset
\if :is_known
  DELETE FROM last_backup;
  INSERT INTO last_backup (made_at)
  SELECT v.at::timestamptz FROM (SELECT nullif(:'at', '') AS at) v WHERE v.at IS NOT NULL;
\endif
SQL
}

# Whether there is a daily backup from the last $1 minutes.
is_recent() { [ -n "$(find . -maxdepth 1 -name 'tavern-*.dump' -mmin "-$1")" ]; }

case "${1:-}" in
  now) now && tell ;;

  daily)
    case "$BACKUP_KEEP_DAYS" in
      '' | *[!0-9]* | 0*) echo "BACKUP_KEEP_DAYS must be a whole number from 1." >&2; exit 1 ;;
    esac
    # Looks at the files and not at the clock, so a restart skips no backup.
    while true; do
      # Old backups go only after a new one, so a broken database keeps them. The
      # newest ones stay at any age: a new and still empty server, or one that was
      # off for a month, must not delete what it can be restored from.
      if ! is_recent 1430 && now; then
        ls -t | grep '\.dump$' | tail -n "+$((BACKUP_KEEP_DAYS + 1))" | while IFS= read -r old; do
          find "./$old" -mmin "+$((BACKUP_KEEP_DAYS * 1440))" -delete
        done
        find . -maxdepth 1 -name '.*.partial' -mmin +1440 -delete
      fi
      tell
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
      echo "The database is in use. Stop the server first: docker compose stop tavern_server" >&2
      exit 1
    fi
    # Complete before anything is dropped: psql would take half a file for all of it.
    sql=".restore-$$.partial"
    trap 'rm -f "$sql"' EXIT
    { echo 'DROP OWNED BY CURRENT_USER;'; pg_restore --no-owner --file=- "$file"; } > "$sql" || exit 1
    # The till may have got these sales after the backup was made. Sending them
    # again would make a second fiscal receipt, so staff have to look there first.
    # The server does the same with bills that are open now, once it knows of this.
    cat >> "$sql" << 'SQL'
DO $$ BEGIN
  IF to_regclass('public.fiscal_receipts') IS NOT NULL THEN
    UPDATE public.fiscal_receipts
    SET status = 'stopped', problem = 'unclear', problem_detail = NULL
    WHERE status IN ('queued', 'sending', 'stopped');
  END IF;
END $$;
-- As in migration 0036, which a backup can be older than.
CREATE TABLE IF NOT EXISTS public.last_restore (
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  restored_at timestamptz NOT NULL
);
DELETE FROM public.last_restore;
INSERT INTO public.last_restore (restored_at) VALUES (now());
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
