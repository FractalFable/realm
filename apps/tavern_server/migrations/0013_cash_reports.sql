-- What staff counted at the end of a shift. The payments it covers say what
-- there should have been.
CREATE TABLE cash_reports (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  -- Who counted. Accounts are disabled, not deleted.
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE RESTRICT,
  scope text NOT NULL CHECK (scope IN ('own', 'everyone')),
  currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  opening_float_minor_units bigint NOT NULL
    CHECK (opening_float_minor_units >= 0),
  -- All the cash that was there, the opening float included.
  counted_minor_units bigint NOT NULL CHECK (counted_minor_units >= 0),
  note filled_text CHECK (char_length(note) <= 200),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX cash_reports_account_id_idx ON cash_reports (account_id);

-- Every payment is in at most one report.
CREATE TABLE cash_report_payments (
  payment_id bigint PRIMARY KEY
    REFERENCES payment_events (id) ON DELETE RESTRICT,
  report_id bigint NOT NULL REFERENCES cash_reports (id) ON DELETE RESTRICT
);

CREATE INDEX cash_report_payments_report_id_idx
  ON cash_report_payments (report_id);

-- Rows are only added, as in payment_events.
CREATE FUNCTION refuse_cash_report_change() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION '% is append-only', TG_TABLE_NAME;
END
$$;

CREATE TRIGGER cash_reports_append_only
  BEFORE UPDATE OR DELETE OR TRUNCATE ON cash_reports
  FOR EACH STATEMENT EXECUTE FUNCTION refuse_cash_report_change();

CREATE TRIGGER cash_report_payments_append_only
  BEFORE UPDATE OR DELETE OR TRUNCATE ON cash_report_payments
  FOR EACH STATEMENT EXECUTE FUNCTION refuse_cash_report_change();
