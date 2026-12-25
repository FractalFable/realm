-- What a choice or an extra takes each time that a guest picks it, on top of
-- what the item itself takes. Not a foreign key either: saving a group of
-- options deletes them and adds them again.
CREATE TABLE stock_option_uses (
  stock_id uuid NOT NULL REFERENCES stock_items (id) ON DELETE CASCADE,
  option_id menu_id NOT NULL,
  amount integer NOT NULL CHECK (amount BETWEEN 1 AND 10000),
  -- As in stock_uses.
  made_sold_out boolean NOT NULL DEFAULT false,
  PRIMARY KEY (stock_id, option_id)
);

CREATE INDEX stock_option_uses_option_id_idx ON stock_option_uses (option_id);
