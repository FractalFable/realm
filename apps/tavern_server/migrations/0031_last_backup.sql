-- When the newest backup was made, for the admins. The backup service writes it,
-- see deploy/tavern/backup.sh. Without a row, there is none.
CREATE TABLE last_backup (
  -- There is only one.
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  made_at timestamptz NOT NULL
);
