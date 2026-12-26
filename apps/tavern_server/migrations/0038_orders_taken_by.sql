-- The staff member who took the order. Empty if a guest placed it, and for every
-- order from before there was this column.
ALTER TABLE orders
  ADD COLUMN taken_by uuid REFERENCES accounts (id) ON DELETE SET NULL;

CREATE INDEX orders_taken_by_idx ON orders (taken_by)
  WHERE taken_by IS NOT NULL;
