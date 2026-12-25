-- Has a row while staff have paused takeaway. Guests cannot order without a
-- table then.
CREATE TABLE takeaway_pause (
  -- There is only one.
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  paused_at timestamptz NOT NULL DEFAULT now()
);
