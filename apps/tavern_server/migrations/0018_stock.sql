-- What the venue counts. Optional: without rows, orders change nothing here.
CREATE TABLE stock_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name filled_text NOT NULL CONSTRAINT stock_items_name_key UNIQUE
    CHECK (char_length(name) <= 60),
  -- What a full keg or bottle holds. NULL for what is sold by the piece.
  container_ml integer CHECK (container_ml BETWEEN 1 AND 1000000),
  -- Pieces, or full containers besides the open one. Both numbers are
  -- estimates, and negative if guests ordered more than anybody counted.
  in_stock integer NOT NULL DEFAULT 0,
  open_ml integer NOT NULL DEFAULT 0,
  low_at integer NOT NULL CHECK (low_at >= 0),
  CHECK (container_ml IS NOT NULL OR open_ml = 0)
);

-- What one serving of an item on the menu takes, in pieces or millilitres. The
-- item is not a foreign key, because importing a menu deletes every item and
-- adds it again.
CREATE TABLE stock_uses (
  stock_id uuid NOT NULL REFERENCES stock_items (id) ON DELETE CASCADE,
  item_id menu_id NOT NULL,
  amount integer NOT NULL CHECK (amount BETWEEN 1 AND 10000),
  -- Whether the item is sold out because this ran out, and not because
  -- somebody said so.
  made_sold_out boolean NOT NULL DEFAULT false,
  PRIMARY KEY (stock_id, item_id)
);

CREATE INDEX stock_uses_item_id_idx ON stock_uses (item_id);

-- Every change of a level, as differences. Rows are only added.
CREATE TABLE stock_changes (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  stock_id uuid NOT NULL REFERENCES stock_items (id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (
    kind IN ('sold', 'returned', 'counted', 'received', 'opened')
  ),
  in_stock integer NOT NULL,
  open_ml integer NOT NULL,
  order_id uuid REFERENCES orders (id) ON DELETE CASCADE,
  account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  changed_at timestamptz NOT NULL DEFAULT now(),
  -- An order takes from each thing once, and gives it back once.
  CONSTRAINT stock_changes_order_key UNIQUE (order_id, stock_id, kind),
  CHECK ((kind IN ('sold', 'returned')) = (order_id IS NOT NULL))
);

CREATE INDEX stock_changes_stock_id_idx ON stock_changes (stock_id, id);
CREATE INDEX stock_changes_account_id_idx ON stock_changes (account_id);
