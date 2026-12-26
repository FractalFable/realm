-- The late rounds of checklists that staff were told about, so that nobody hears
-- of one twice. Rows go away with the ticks of that day.
CREATE TABLE checklist_notices (
  checklist_id uuid NOT NULL REFERENCES checklists (id) ON DELETE CASCADE,
  -- The round, as in checklist_ticks.
  day date NOT NULL,
  start_minute integer NOT NULL CHECK (start_minute BETWEEN 0 AND 2879),
  PRIMARY KEY (checklist_id, day, start_minute)
);
