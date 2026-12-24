-- Authoritative match records and deterministic action logs for replays.
CREATE TABLE matches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  mode text NOT NULL CHECK (mode IN ('room', 'casual', 'ranked')),
  p1_account_id uuid NOT NULL REFERENCES accounts (id),
  p2_account_id uuid NOT NULL REFERENCES accounts (id),
  seed integer NOT NULL,
  pack_version text NOT NULL,
  p1_deck_jsonb jsonb NOT NULL,
  p2_deck_jsonb jsonb NOT NULL,
  allow_spectators boolean NOT NULL DEFAULT true,
  status text NOT NULL CHECK (status IN ('active', 'finished')),
  winner_seat text CHECK (winner_seat IN ('p1', 'p2')),
  end_reason text CHECK (
    end_reason IN ('zeroLifeDamage', 'deckOut', 'concede', 'disconnectForfeit')
  ),
  started_at timestamptz NOT NULL DEFAULT now(),
  ended_at timestamptz
);

CREATE INDEX matches_started_idx ON matches (started_at DESC);
CREATE INDEX matches_p1_idx ON matches (p1_account_id);
CREATE INDEX matches_p2_idx ON matches (p2_account_id);

CREATE TABLE match_actions (
  match_id uuid NOT NULL REFERENCES matches (id) ON DELETE CASCADE,
  seq integer NOT NULL CHECK (seq >= 1),
  actor_seat text NOT NULL CHECK (actor_seat IN ('p1', 'p2')),
  action_jsonb jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (match_id, seq)
);
