-- An older server may still run. The new references lock matches and accounts,
-- and it uses matches first, so this keeps both from waiting for each other.
LOCK TABLE matches IN ACCESS EXCLUSIVE MODE;

-- The moments that players marked in their matches, to find them in the replay.
-- `seq` is the last action before the moment, or 0 before the first one. Only
-- the player who set a checkpoint gets to see it.
CREATE TABLE match_checkpoints (
  match_id uuid NOT NULL REFERENCES matches (id) ON DELETE CASCADE,
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  seq integer NOT NULL CHECK (seq >= 0),
  set_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (match_id, account_id, seq)
);

CREATE INDEX match_checkpoints_account_idx ON match_checkpoints (account_id);
