-- What a table has ordered until it pays.
CREATE TABLE bills (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  table_id uuid REFERENCES venue_tables (id) ON DELETE SET NULL,
  currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  opened_at timestamptz NOT NULL DEFAULT now(),
  closed_at timestamptz CHECK (closed_at >= opened_at),
  -- So a table with an open bill cannot be deleted.
  CONSTRAINT bills_open_table CHECK (
    table_id IS NOT NULL OR closed_at IS NOT NULL
  )
);

CREATE INDEX bills_table_id_idx ON bills (table_id);
CREATE UNIQUE INDEX bills_one_open_idx ON bills (table_id)
  WHERE closed_at IS NULL;

CREATE TABLE orders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- Short, for talking about it. Numbers can be missing.
  number bigint GENERATED ALWAYS AS IDENTITY UNIQUE,
  bill_id uuid NOT NULL REFERENCES bills (id) ON DELETE RESTRICT,
  -- Copies from when the order came in, because tables are renamed and deleted.
  table_name filled_text NOT NULL,
  table_zone filled_text,
  -- The guest's app has the token. Here is only its SHA-256 hash.
  token_hash bytea NOT NULL UNIQUE CHECK (octet_length(token_hash) = 32),
  status text NOT NULL DEFAULT 'placed' CHECK (
    status IN ('placed', 'accepted', 'ready', 'served', 'cancelled')
  ),
  note filled_text CHECK (char_length(note) <= 300),
  placed_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX orders_bill_id_idx ON orders (bill_id);
CREATE INDEX orders_open_idx ON orders (number)
  WHERE status NOT IN ('served', 'cancelled');

-- The names and prices are copies, because the menu changes. The currency is
-- on the bill.
CREATE TABLE order_lines (
  order_id uuid NOT NULL REFERENCES orders (id) ON DELETE CASCADE,
  position integer NOT NULL,
  item_id menu_id NOT NULL,
  name localized_text NOT NULL,
  quantity integer NOT NULL CHECK (quantity BETWEEN 1 AND 50),
  unit_price_minor_units bigint NOT NULL CHECK (unit_price_minor_units >= 0),
  PRIMARY KEY (order_id, position)
);

-- Who moved an order on, and when. Rows are only added.
CREATE TABLE order_status_changes (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id uuid NOT NULL REFERENCES orders (id) ON DELETE CASCADE,
  status text NOT NULL CHECK (
    status IN ('accepted', 'ready', 'served', 'cancelled')
  ),
  account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  changed_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX order_status_changes_order_id_idx
  ON order_status_changes (order_id);
CREATE INDEX order_status_changes_account_id_idx
  ON order_status_changes (account_id);
