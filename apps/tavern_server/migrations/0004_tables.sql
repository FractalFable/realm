-- Sorts table 2 before table 10.
CREATE COLLATION natural_order (provider = icu, locale = 'und-u-kn-true');

-- The venue's tables. Whoever has a table's code can order to it, so the code
-- is random. It is stored as it is, because admins print it again.
CREATE TABLE venue_tables (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name filled_text NOT NULL CHECK (char_length(name) <= 40),
  -- Where it stands, such as the terrace. NULL if the venue has no zones.
  zone filled_text CHECK (char_length(zone) <= 40),
  code text NOT NULL UNIQUE
    CHECK (code ~ '^[A-Za-z0-9_-]{12,64}$' AND code !~ '^[0-9]+$'),
  CONSTRAINT venue_tables_name_key UNIQUE NULLS NOT DISTINCT (zone, name)
);
