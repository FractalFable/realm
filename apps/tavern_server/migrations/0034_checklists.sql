-- What staff have to do again and again, such as before opening.
CREATE TABLE checklists (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name filled_text NOT NULL CONSTRAINT checklists_name_key UNIQUE
    CHECK (char_length(name) <= 60),
  -- One line of text each, in order.
  tasks text[] NOT NULL CHECK (
    cardinality(tasks) BETWEEN 1 AND 60
    AND array_position(tasks, NULL) IS NULL
  ),
  -- The days that it starts on, from 1 for Monday to 7 for Sunday.
  days integer[] NOT NULL CHECK (
    cardinality(days) BETWEEN 1 AND 7 AND days <@ ARRAY[1, 2, 3, 4, 5, 6, 7]
  ),
  -- Minutes since midnight, in the venue's local time. Ending at or before the
  -- start means the next day.
  starts_at integer NOT NULL CHECK (starts_at BETWEEN 0 AND 1439),
  ends_at integer NOT NULL CHECK (ends_at BETWEEN 0 AND 1439),
  -- From one round to the next. NULL for one round a day.
  every_minutes integer CHECK (every_minutes BETWEEN 15 AND 1439),
  -- When the tasks or the times last changed.
  changed_at timestamptz NOT NULL DEFAULT now()
);

-- What is done. Rows go away after a while, see checklistHistory in
-- tavern_core.
CREATE TABLE checklist_ticks (
  checklist_id uuid NOT NULL REFERENCES checklists (id) ON DELETE CASCADE,
  -- The round, by the day that it belongs to and the minutes from the start of
  -- that day. From 1440 on, that is after midnight.
  day date NOT NULL,
  start_minute integer NOT NULL CHECK (start_minute BETWEEN 0 AND 2879),
  -- The text of the task then, because admins can change it.
  task text NOT NULL,
  done_by uuid REFERENCES accounts (id) ON DELETE SET NULL,
  done_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (checklist_id, day, start_minute, task)
);

CREATE INDEX checklist_ticks_day_idx ON checklist_ticks (day);
CREATE INDEX checklist_ticks_done_by_idx ON checklist_ticks (done_by);
