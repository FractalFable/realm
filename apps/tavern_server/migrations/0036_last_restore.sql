-- When this database was last restored from a backup. Only the backup service
-- writes it, see deploy/tavern/backup.sh. It creates the table itself if the
-- backup is from before there was one. Without a row, there was no restore.
CREATE TABLE IF NOT EXISTS last_restore (
  -- There is only one.
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  restored_at timestamptz NOT NULL
);
