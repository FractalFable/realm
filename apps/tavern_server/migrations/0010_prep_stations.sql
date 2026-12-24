-- An older server may still run. All that uses order_lines touches orders first,
-- so whoever waits for this holds nothing that the rest needs.
LOCK TABLE orders IN ACCESS EXCLUSIVE MODE;

-- Who makes what is in a category: the names of PrepStation in tavern_core.
-- Everything is the bar's until an admin says otherwise. No domain here: that
-- would rewrite the tables, and whoever began to read before would see no rows.
ALTER TABLE menu_categories
  ADD COLUMN station text NOT NULL DEFAULT 'bar'
    CHECK (station IN ('bar', 'kitchen'));

-- The stations that have made their part of an order.
CREATE TABLE order_finished_parts (
  order_id uuid NOT NULL REFERENCES orders (id) ON DELETE CASCADE,
  station text NOT NULL CHECK (station IN ('bar', 'kitchen')),
  account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  finished_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (order_id, station)
);

CREATE INDEX order_finished_parts_account_id_idx
  ON order_finished_parts (account_id);

-- A copy from when the order came in, because the menu changes.
ALTER TABLE order_lines
  ADD COLUMN station text NOT NULL DEFAULT 'bar'
    CHECK (station IN ('bar', 'kitchen'));
