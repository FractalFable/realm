-- An older server may still run. Whatever it does with matches and other tables
-- in one transaction begins with this lock (`MatchRepository.lockStarts`), so
-- this keeps the two from waiting for each other.
SELECT pg_advisory_xact_lock(hashtext('corsair_match_start'));

CREATE TABLE tournaments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL CHECK (char_length(trim(name)) BETWEEN 1 AND 60),
  status text NOT NULL CHECK (
    status IN ('signUp', 'running', 'finished', 'cancelled')
  ),
  host_account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  -- How many play the bracket, as the host chose, or NULL for the usual number.
  bracket_size integer CHECK (bracket_size IN (0, 2, 4, 8, 16)),
  -- Its rounds and results, from the start on.
  tournament_jsonb jsonb,
  -- The highest number that a player has had. Nobody else gets it again.
  last_number integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  changed_at timestamptz NOT NULL DEFAULT now(),
  CHECK (status NOT IN ('running', 'finished') OR tournament_jsonb IS NOT NULL),
  CHECK (status <> 'signUp' OR tournament_jsonb IS NULL)
);

CREATE INDEX tournaments_status_idx ON tournaments (status, changed_at DESC);
CREATE INDEX tournaments_host_idx ON tournaments (host_account_id);

-- Who has signed up, and with which deck. `number` stands for them in
-- `tournament_jsonb`.
CREATE TABLE tournament_players (
  tournament_id uuid NOT NULL REFERENCES tournaments (id) ON DELETE CASCADE,
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  number integer NOT NULL CHECK (number >= 1),
  deck_jsonb jsonb NOT NULL,
  PRIMARY KEY (tournament_id, account_id),
  UNIQUE (tournament_id, number)
);

CREATE INDEX tournament_players_account_idx ON tournament_players (account_id);

-- Games of a tournament have to end in time, because all others wait for the
-- next round. `last_turn` is set once the time is over.
ALTER TABLE matches
  DROP CONSTRAINT matches_mode_check,
  ADD CONSTRAINT matches_mode_check CHECK (
    mode IN ('room', 'casual', 'ranked', 'arena', 'tournament')
  ),
  DROP CONSTRAINT matches_end_reason_check,
  ADD CONSTRAINT matches_end_reason_check CHECK (
    end_reason IN (
      'zeroLifeDamage', 'deckOut', 'concede', 'disconnectForfeit', 'effect',
      'timeLimit', 'roundTime'
    )
  ),
  ADD COLUMN ends_at timestamptz,
  ADD COLUMN last_turn integer,
  ADD COLUMN tournament_id uuid REFERENCES tournaments (id) ON DELETE SET NULL;

CREATE INDEX matches_ends_at_idx ON matches (ends_at)
  WHERE status = 'active' AND ends_at IS NOT NULL;
CREATE INDEX matches_tournament_idx ON matches (tournament_id)
  WHERE tournament_id IS NOT NULL;
