-- Multiplayer rooms and Casual/Ranked matchmaking queue.
CREATE TABLE rooms (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  title text NOT NULL CHECK (char_length(trim(title)) BETWEEN 1 AND 80),
  visibility text NOT NULL CHECK (visibility IN ('publicRoom', 'privateRoom')),
  status text NOT NULL CHECK (status IN ('waiting', 'active', 'finished')),
  host_account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  host_deck_jsonb jsonb NOT NULL,
  guest_account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  allow_spectators boolean NOT NULL DEFAULT true,
  match_id uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX rooms_status_visibility_idx
  ON rooms (status, visibility, created_at DESC);

CREATE TABLE matchmaking_queue (
  account_id uuid PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
  mode text NOT NULL CHECK (mode IN ('casual', 'ranked')),
  deck_jsonb jsonb NOT NULL,
  mmr integer NOT NULL,
  enqueued_at timestamptz NOT NULL DEFAULT now(),
  matched_match_id uuid
);

CREATE INDEX matchmaking_queue_mode_enqueued_idx
  ON matchmaking_queue (mode, enqueued_at ASC)
  WHERE matched_match_id IS NULL;
