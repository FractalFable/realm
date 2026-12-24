-- An older server may still run. All that uses order_lines touches orders first,
-- so whoever waits for this holds nothing that the rest needs.
LOCK TABLE orders IN ACCESS EXCLUSIVE MODE;

-- What the guest picked, such as [{"id": "oat", "name": {"en": "Oat milk"},
-- "priceMinorUnits": 40}]. Copies, because the menu changes. The unit price of
-- the line has these prices in it already, so never add them again.
ALTER TABLE order_lines
  ADD COLUMN options jsonb NOT NULL DEFAULT '[]'
    CHECK (jsonb_typeof(options) = 'array');
