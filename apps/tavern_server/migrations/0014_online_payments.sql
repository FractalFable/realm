-- Payments of guests on the website, which no staff member takes.
ALTER TABLE payment_events
  ALTER COLUMN account_id DROP NOT NULL,
  DROP CONSTRAINT payment_events_method_check,
  ADD CONSTRAINT payment_events_method_check CHECK (
    method IN ('cash', 'card', 'online')
  ),
  ADD CONSTRAINT payment_events_account_check CHECK (
    (method = 'online') = (account_id IS NULL)
  );

-- Every time that a guest went to pay on the website, and what became of it.
CREATE TABLE online_payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  bill_id uuid NOT NULL REFERENCES bills (id) ON DELETE RESTRICT,
  -- The guest's newest order, to tell the guests at a table apart.
  order_id uuid NOT NULL REFERENCES orders (id) ON DELETE RESTRICT,
  -- Copies from when the guest started, because tables are renamed and deleted.
  table_name filled_text NOT NULL,
  table_zone filled_text,
  -- In the currency of the bill.
  amount_minor_units bigint NOT NULL CHECK (amount_minor_units > 0),
  -- What the payment service calls it. NULL until it has answered.
  transaction_id text UNIQUE CHECK (char_length(transaction_id) BETWEEN 1 AND 100),
  -- Even a failed one can still become paid, never the other way round.
  status text NOT NULL DEFAULT 'pending' CHECK (
    status IN ('pending', 'paid', 'failed')
  ),
  started_at timestamptz NOT NULL DEFAULT now(),
  -- The guest cannot pay after this.
  expires_at timestamptz NOT NULL CHECK (expires_at > started_at),
  -- When the server last asked the payment service about it.
  checked_at timestamptz,
  paid_at timestamptz,
  -- The part that was no longer due when the money came. It is not in
  -- payment_events, and staff have to give it back.
  excess_minor_units bigint NOT NULL DEFAULT 0 CHECK (
    excess_minor_units BETWEEN 0 AND amount_minor_units
  ),
  returned_at timestamptz,
  -- Who gave it back.
  returned_by uuid REFERENCES accounts (id) ON DELETE SET NULL,
  CHECK ((status = 'paid') = (paid_at IS NOT NULL)),
  CHECK (status <> 'paid' OR transaction_id IS NOT NULL),
  CHECK (excess_minor_units = 0 OR status = 'paid'),
  CHECK (returned_at IS NULL OR excess_minor_units > 0),
  CHECK (returned_by IS NULL OR returned_at IS NOT NULL)
);

CREATE INDEX online_payments_bill_id_idx ON online_payments (bill_id);
CREATE INDEX online_payments_order_id_idx ON online_payments (order_id);
CREATE INDEX online_payments_returned_by_idx ON online_payments (returned_by);
CREATE INDEX online_payments_unpaid_idx ON online_payments (started_at)
  WHERE status <> 'paid';
CREATE INDEX online_payments_money_back_idx ON online_payments (paid_at)
  WHERE excess_minor_units > 0 AND returned_at IS NULL;
