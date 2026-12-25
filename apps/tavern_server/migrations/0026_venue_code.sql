-- What guests have to type to order at a table, if the venue wants that. Staff
-- write it on a board, so it is no secret in the venue.
CREATE TABLE venue_code (
  -- There is only one.
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  -- VenueCode in tavern_core.
  code text NOT NULL CHECK (code ~ '^[2-9CDFGHJKMNPQRTVWXY]{4}$'),
  changed_at timestamptz NOT NULL DEFAULT now()
);
