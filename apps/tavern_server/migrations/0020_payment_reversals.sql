-- Money that goes back, as rows with a negative amount.
ALTER TABLE payment_events
  -- payment: a guest paid.
  -- undo: the payment never happened, such as after a wrong tap. The guest
  -- owes the money again.
  -- refund: the guest got money back for a bill that stays paid.
  ADD COLUMN kind text NOT NULL DEFAULT 'payment'
    CONSTRAINT payment_events_kind_check
    CHECK (kind IN ('payment', 'undo', 'refund')),
  -- The payment that an undo or a refund is about.
  ADD COLUMN payment_id bigint
    REFERENCES payment_events (id) ON DELETE RESTRICT,
  -- Why there was a refund.
  ADD COLUMN reason text
    CONSTRAINT payment_events_reason_check
    CHECK (char_length(reason) BETWEEN 1 AND 200),
  DROP CONSTRAINT payment_events_amount_minor_units_check,
  ADD CONSTRAINT payment_events_amount_minor_units_check CHECK (
    CASE kind WHEN 'payment' THEN amount_minor_units > 0
      ELSE amount_minor_units < 0 END
  ),
  -- Nobody takes what guests pay online, but somebody always gives it back.
  DROP CONSTRAINT payment_events_account_check,
  ADD CONSTRAINT payment_events_account_check CHECK (
    (method = 'online' AND kind = 'payment') = (account_id IS NULL)
  ),
  ADD CONSTRAINT payment_events_payment_id_check CHECK (
    (kind = 'payment') = (payment_id IS NULL)
  ),
  ADD CONSTRAINT payment_events_refund_reason_check CHECK (
    (kind = 'refund') = (reason IS NOT NULL)
  );

CREATE INDEX payment_events_payment_id_idx ON payment_events (payment_id);
CREATE UNIQUE INDEX payment_events_one_undo_idx ON payment_events (payment_id)
  WHERE kind = 'undo';

-- What goes back has to fit the payment that it is about. Rows cannot be
-- corrected later.
CREATE FUNCTION check_payment_reversal() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NOT EXISTS (
    SELECT FROM payment_events p
    WHERE p.id = NEW.payment_id AND p.kind = 'payment'
      AND p.bill_id = NEW.bill_id
      AND CASE NEW.kind
        WHEN 'undo' THEN p.method = NEW.method
          AND p.amount_minor_units = -NEW.amount_minor_units
          AND NOT EXISTS (SELECT FROM payment_events r WHERE r.payment_id = p.id)
        ELSE p.amount_minor_units + NEW.amount_minor_units >= (
            SELECT coalesce(-sum(r.amount_minor_units), 0)
            FROM payment_events r WHERE r.payment_id = p.id
          )
          AND NOT EXISTS (
            SELECT FROM payment_events r
            WHERE r.payment_id = p.id AND r.kind = 'undo'
          )
        END
  ) THEN
    RAISE EXCEPTION 'This % does not fit its payment', NEW.kind;
  END IF;
  RETURN NEW;
END
$$;

CREATE TRIGGER payment_events_check_reversal
  BEFORE INSERT ON payment_events
  FOR EACH ROW WHEN (NEW.kind <> 'payment')
  EXECUTE FUNCTION check_payment_reversal();

-- What staff have to correct in the till themselves, because it already has the
-- sale, and tills offer no way to do that from here.
CREATE TABLE fiscal_corrections (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  bill_id uuid NOT NULL REFERENCES bills (id) ON DELETE RESTRICT,
  -- undo: cancel the whole receipt. The bill gets a new one once it is paid.
  -- refund: make one for the money that went back.
  kind text NOT NULL CHECK (kind IN ('undo', 'refund')),
  -- The price on the receipt, or the money that went back.
  amount_minor_units bigint NOT NULL CHECK (amount_minor_units > 0),
  -- From the receipt, if it was cancelled. A refund leaves it as it is.
  till_id text CHECK (char_length(till_id) BETWEEN 1 AND 100),
  issuer_code text CHECK (char_length(issuer_code) BETWEEN 1 AND 100),
  office_code text CHECK (char_length(office_code) BETWEEN 1 AND 100),
  created_at timestamptz NOT NULL DEFAULT now(),
  done_at timestamptz,
  -- Who has corrected it.
  done_by uuid REFERENCES accounts (id) ON DELETE SET NULL,
  CHECK (done_by IS NULL OR done_at IS NOT NULL)
);

CREATE INDEX fiscal_corrections_bill_id_idx ON fiscal_corrections (bill_id);
CREATE INDEX fiscal_corrections_done_by_idx ON fiscal_corrections (done_by);
CREATE INDEX fiscal_corrections_open_idx ON fiscal_corrections (id)
  WHERE done_at IS NULL;
