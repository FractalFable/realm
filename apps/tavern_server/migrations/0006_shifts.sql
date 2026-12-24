-- Kinds of shift that the venue often has. They only fill in the form for a new
-- shift, so nothing refers to them.
CREATE TABLE shift_types (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name filled_text NOT NULL UNIQUE CHECK (char_length(name) <= 40),
  -- Minutes since midnight. Ending at or before the start means the next day.
  starts_at integer NOT NULL CHECK (starts_at BETWEEN 0 AND 1439),
  ends_at integer NOT NULL CHECK (ends_at BETWEEN 0 AND 1439)
);

-- So that a constraint can compare accounts without an extension.
CREATE TYPE uuid_range AS RANGE (subtype = uuid);

-- Who works when, in the venue's local time.
CREATE TABLE shifts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  day date NOT NULL CHECK (day BETWEEN '2000-01-01' AND '9999-12-31'),
  name filled_text CHECK (char_length(name) <= 40),
  starts_at integer NOT NULL CHECK (starts_at BETWEEN 0 AND 1439),
  ends_at integer NOT NULL CHECK (ends_at BETWEEN 0 AND 1439),
  -- Nobody works twice at the same time.
  CONSTRAINT shifts_overlap EXCLUDE USING gist (
    uuid_range(account_id, account_id, '[]') WITH &&,
    opening_minutes(day - date '2000-01-01', starts_at, ends_at) WITH &&
  )
);

CREATE INDEX shifts_day_idx ON shifts (day);
CREATE INDEX shifts_account_id_idx ON shifts (account_id);
