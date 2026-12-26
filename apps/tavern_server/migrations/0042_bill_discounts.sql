-- An older server may still run. It locks orders before it reads their lines, and
-- then changes the order, so nothing less than this keeps both from waiting for
-- each other.
LOCK TABLE orders IN ACCESS EXCLUSIVE MODE;

-- What staff have taken off a line of an order, in percent. Then the line has
-- what one piece cost before that, and unit_price_minor_units is what is left,
-- so everything that adds up order_lines is right without these columns.
ALTER TABLE order_lines
  ADD COLUMN percent_off integer CHECK (percent_off BETWEEN 1 AND 100),
  ADD COLUMN ordered_price_minor_units bigint,
  ADD CONSTRAINT order_lines_discount CHECK (
    (percent_off IS NULL) = (ordered_price_minor_units IS NULL)
    AND ordered_price_minor_units >= unit_price_minor_units
  );

-- Who gave which discount. Rows are only added.
CREATE TABLE order_discounts (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  -- The line can go away later, when staff remove all of it.
  order_id uuid NOT NULL REFERENCES orders (id) ON DELETE CASCADE,
  position integer NOT NULL,
  -- 0 takes an earlier discount back.
  percent_off integer NOT NULL CHECK (percent_off BETWEEN 0 AND 100),
  quantity integer NOT NULL CHECK (quantity BETWEEN 1 AND 50),
  -- What one piece cost before and after.
  old_price_minor_units bigint NOT NULL CHECK (old_price_minor_units >= 0),
  new_price_minor_units bigint NOT NULL CHECK (new_price_minor_units >= 0),
  account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  given_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX order_discounts_order_id_idx ON order_discounts (order_id);
CREATE INDEX order_discounts_account_id_idx ON order_discounts (account_id);
