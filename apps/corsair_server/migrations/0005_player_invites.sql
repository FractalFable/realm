-- Invites for new players while registration is invite-only. Using one deletes
-- its row. Only the hash of its code is kept, so a leaked backup lets nobody in.
CREATE TABLE player_invites (
  code_hash bytea PRIMARY KEY CHECK (octet_length(code_hash) = 32),
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL
);
