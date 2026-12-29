-- An older server may still run. Whatever it does with matches and other tables
-- in one transaction begins with this lock (`MatchRepository.lockStarts`), so
-- this keeps the two from waiting for each other.
SELECT pg_advisory_xact_lock(hashtext('corsair_match_start'));

-- Matches between players who have drafted their decks in the arena.
ALTER TABLE matches
  DROP CONSTRAINT matches_mode_check,
  ADD CONSTRAINT matches_mode_check CHECK (
    mode IN ('room', 'casual', 'ranked', 'arena')
  );

-- The latest run of each player in the online arena.
CREATE TABLE arena_runs (
  account_id uuid PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
  run_id uuid NOT NULL DEFAULT gen_random_uuid(),
  -- With the seed that decides what is on offer, which no player may learn.
  run_jsonb jsonb NOT NULL,
  best_wins integer CHECK (best_wins >= 0),
  -- While the player looks for an opponent: since when, and when their app last
  -- asked. Whoever has closed it is not matched.
  waiting_since timestamptz,
  asked_at timestamptz,
  -- The match whose result does not count in the run yet.
  match_id uuid,
  CHECK ((waiting_since IS NULL) = (asked_at IS NULL)),
  CHECK (waiting_since IS NULL OR match_id IS NULL)
);

CREATE INDEX arena_runs_waiting_idx ON arena_runs (waiting_since)
  WHERE waiting_since IS NOT NULL;
