-- Songs that guests want to hear. Rows go away once they no longer count, see
-- songRequestLifetime in tavern_core.
CREATE TABLE song_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  table_id uuid NOT NULL REFERENCES venue_tables (id) ON DELETE CASCADE,
  title text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 80),
  -- NULL if the guest did not say.
  artist text CHECK (char_length(artist) BETWEEN 1 AND 80),
  status text NOT NULL DEFAULT 'waiting'
    CHECK (status IN ('waiting', 'played', 'declined')),
  requested_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX song_requests_table_id_idx ON song_requests (table_id);
