-- When the till got a sale. Statistics need it, because a receipt can be
-- finished on a later day. Empty for what the till got before there was this
-- column, and for receipts that staff made by hand.
ALTER TABLE fiscal_receipts ADD COLUMN accepted_at timestamptz;

-- From the receipt that was cancelled, or when staff had finished it by hand.
-- Empty for refunds, and for what was cancelled before there was this column.
ALTER TABLE fiscal_corrections ADD COLUMN accepted_at timestamptz;
