-- What an account keeps for the devices of its player, such as their voyage.
-- The app decides what is in it; the server only hands it on. `revision` counts
-- all changes of an account, so a device sees what is new to it. One that is gone
-- keeps its row without data for a while, so that no revision comes twice.
CREATE TABLE account_saves (
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
  revision bigint NOT NULL CHECK (revision > 0),
  format integer NOT NULL CHECK (format > 0),
  data text,
  saved_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (account_id, name),
  UNIQUE (account_id, revision)
);
