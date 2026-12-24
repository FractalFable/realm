-- Cloud-persisted player decks with server-computed legality flags.
CREATE TABLE decks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  name text NOT NULL CHECK (char_length(trim(name)) BETWEEN 1 AND 80),
  leader_card_id text NOT NULL,
  main_deck_jsonb jsonb NOT NULL,
  is_valid boolean NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX decks_owner_updated_idx
  ON decks (owner_account_id, updated_at DESC);
