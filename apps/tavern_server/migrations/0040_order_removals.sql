-- An older server may still run. All that changes the stock for an order touches
-- orders first, so whoever waits for this holds nothing that the rest needs.
LOCK TABLE orders IN ACCESS EXCLUSIVE MODE;

-- What staff have taken off orders, such as after a mistake. Rows are only added.
-- The line in order_lines has only what is left, and goes away with the last
-- piece, so everything that adds up order_lines is right without this table.
CREATE TABLE order_removals (
  order_id uuid NOT NULL REFERENCES orders (id) ON DELETE CASCADE,
  position integer NOT NULL,
  -- How many there were before.
  seen integer NOT NULL CHECK (seen BETWEEN 1 AND 50),
  quantity integer NOT NULL CHECK (quantity BETWEEN 1 AND seen),
  -- Copies of what the line had.
  item_id menu_id NOT NULL,
  name localized_text NOT NULL,
  unit_price_minor_units bigint NOT NULL CHECK (unit_price_minor_units >= 0),
  options jsonb NOT NULL CHECK (jsonb_typeof(options) = 'array'),
  account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  removed_at timestamptz NOT NULL DEFAULT now(),
  -- A line only ever gets shorter, so the same removal cannot happen twice.
  PRIMARY KEY (order_id, position, seen)
);

CREATE INDEX order_removals_account_id_idx ON order_removals (account_id);

-- What goes back into the stock then: removed. An order can have several of
-- those for one thing.
ALTER TABLE stock_changes
  DROP CONSTRAINT stock_changes_kind_check,
  ADD CONSTRAINT stock_changes_kind_check CHECK (
    kind IN ('sold', 'removed', 'returned', 'counted', 'received', 'opened')
  ),
  DROP CONSTRAINT stock_changes_check,
  ADD CONSTRAINT stock_changes_check CHECK (
    (kind IN ('sold', 'removed', 'returned')) = (order_id IS NOT NULL)
  ),
  DROP CONSTRAINT stock_changes_order_key;

CREATE UNIQUE INDEX stock_changes_order_key
  ON stock_changes (order_id, stock_id, kind) WHERE kind <> 'removed';
CREATE INDEX stock_changes_order_id_idx ON stock_changes (order_id)
  WHERE order_id IS NOT NULL;
