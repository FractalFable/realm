-- How many copies of each card a player owns, wants, and plans to buy. The card
-- can be from a pack that only the player has, so it refers to no other table.
CREATE TABLE card_lists (
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  card_id text NOT NULL CHECK (char_length(card_id) BETWEEN 1 AND 64),
  owned integer NOT NULL CHECK (owned BETWEEN 0 AND 999),
  wanted integer NOT NULL CHECK (wanted BETWEEN 0 AND 999),
  to_buy integer NOT NULL CHECK (to_buy BETWEEN 0 AND 999),
  PRIMARY KEY (account_id, card_id),
  CHECK (owned + wanted + to_buy > 0)
);
