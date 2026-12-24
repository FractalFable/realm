-- When a guest called the staff to their table.
CREATE TABLE table_calls (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  table_id uuid NOT NULL REFERENCES venue_tables (id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('waiter', 'bill')),
  called_at timestamptz NOT NULL DEFAULT now(),
  -- NULL while the guest is still waiting.
  finished_at timestamptz CHECK (finished_at >= called_at),
  finished_by uuid REFERENCES accounts (id) ON DELETE SET NULL,
  CHECK (finished_by IS NULL OR finished_at IS NOT NULL)
);

CREATE INDEX table_calls_table_id_idx ON table_calls (table_id);
CREATE INDEX table_calls_finished_by_idx ON table_calls (finished_by);
-- Pressing the button twice is one call.
CREATE UNIQUE INDEX table_calls_one_open_idx ON table_calls (table_id, kind)
  WHERE finished_at IS NULL;
