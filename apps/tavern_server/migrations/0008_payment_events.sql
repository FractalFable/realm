-- An older server, if one still runs, must not put an order on a bill while it
-- closes below. First of all, so that nobody waits for this while it waits.
LOCK TABLE bills IN EXCLUSIVE MODE;

-- Money that staff took for a bill. The currency is on the bill.
CREATE TABLE payment_events (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  -- Made by the staff app, so that sending a payment again adds nothing.
  key text NOT NULL UNIQUE CHECK (key ~ '^[A-Za-z0-9_-]{22}$'),
  bill_id uuid NOT NULL REFERENCES bills (id) ON DELETE RESTRICT,
  method text NOT NULL CHECK (method IN ('cash', 'card')),
  amount_minor_units bigint NOT NULL CHECK (amount_minor_units > 0),
  -- Who took it. Accounts are disabled, not deleted.
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE RESTRICT,
  recorded_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX payment_events_bill_id_idx ON payment_events (bill_id);
CREATE INDEX payment_events_account_id_idx ON payment_events (account_id);

-- Rows are only added, whatever the program tries.
CREATE FUNCTION refuse_payment_change() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'payment_events is append-only';
END
$$;

CREATE TRIGGER payment_events_append_only
  BEFORE UPDATE OR DELETE OR TRUNCATE ON payment_events
  FOR EACH STATEMENT EXECUTE FUNCTION refuse_payment_change();

-- From now on a bill closes by itself once nothing is due. These have nothing
-- that anybody could pay for.
UPDATE bills SET closed_at = greatest(now(), opened_at)
WHERE closed_at IS NULL AND NOT EXISTS (
  SELECT 1 FROM orders o JOIN order_lines l ON l.order_id = o.id
  WHERE o.bill_id = bills.id AND o.status <> 'cancelled'
    AND (l.unit_price_minor_units > 0 OR o.status <> 'served')
);
