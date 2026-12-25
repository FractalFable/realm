-- Tables that guests want to come to. Rows go away soon after, see
-- reservationKeptAfter and closedReservationKept in tavern_core.
CREATE TABLE reservations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- The guest's app has the token. Here is only its SHA-256 hash.
  token_hash bytea NOT NULL UNIQUE CHECK (octet_length(token_hash) = 32),
  -- What the venue's own clock shows then. So it stays 19:00, whatever becomes
  -- of the time zone.
  starts_at timestamp NOT NULL,
  guests integer NOT NULL CHECK (guests > 0),
  name filled_text NOT NULL CHECK (char_length(name) <= 60),
  phone text NOT NULL CHECK (phone ~ '^\+?[0-9]{6,15}$'),
  note filled_text CHECK (char_length(note) <= 300),
  status text NOT NULL DEFAULT 'requested' CHECK (
    status IN ('requested', 'accepted', 'declined', 'cancelled', 'arrived')
  ),
  -- The last time that the status or the table changed.
  changed_at timestamptz NOT NULL,
  -- The table that staff keep free, if they have chosen one.
  table_id uuid REFERENCES venue_tables (id) ON DELETE SET NULL,
  CONSTRAINT reservations_table CHECK (
    table_id IS NULL OR status IN ('accepted', 'arrived')
  )
);

CREATE INDEX reservations_table_id_idx ON reservations (table_id);
