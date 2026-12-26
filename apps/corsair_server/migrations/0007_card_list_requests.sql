-- Which changes of the card lists were made, so that one whose answer got lost
-- can be sent again without counting twice.
CREATE TABLE card_list_requests (
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  request_id text NOT NULL CHECK (request_id ~ '^[0-9a-f]{32}$'),
  made_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (account_id, request_id)
);
