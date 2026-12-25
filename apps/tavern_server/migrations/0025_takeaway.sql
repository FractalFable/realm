-- A takeaway order has a bill of its own, which never has a table. The name of
-- the guest who collects it is in orders.table_name.
ALTER TABLE bills
  ADD COLUMN is_takeaway boolean NOT NULL DEFAULT false,
  DROP CONSTRAINT bills_open_table,
  ADD CONSTRAINT bills_open_table CHECK (
    table_id IS NOT NULL OR closed_at IS NOT NULL OR is_takeaway
  ),
  ADD CONSTRAINT bills_takeaway_table CHECK (
    NOT is_takeaway OR table_id IS NULL
  );
