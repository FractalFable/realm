-- Who delivers something in stock, and how many there should be after that. Both
-- are for the shopping list, and NULL until an admin says so. The server checks
-- that fill_to is above low_at. The database does not, because an older app can
-- still raise low_at alone.
ALTER TABLE stock_items
  ADD COLUMN supplier text CHECK (char_length(supplier) BETWEEN 1 AND 60),
  ADD COLUMN fill_to integer CHECK (fill_to BETWEEN 1 AND 100000);
