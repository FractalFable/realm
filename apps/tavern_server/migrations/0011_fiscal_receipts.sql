-- Whether the venue's till makes a fiscal receipt for each bill that closes, and
-- what the till calls the ways to pay. One row.
CREATE TABLE fiscal_settings (
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  -- Bills that close while this is off never get a receipt from here.
  is_on boolean NOT NULL DEFAULT false,
  cash_method_id text CHECK (cash_method_id ~ '^[!-~]{1,64}$'),
  card_method_id text CHECK (card_method_id ~ '^[!-~]{1,64}$'),
  CHECK (
    NOT is_on OR (cash_method_id IS NOT NULL AND card_method_id IS NOT NULL)
  )
);

INSERT INTO fiscal_settings DEFAULT VALUES;

-- What the till calls the items on the menu. Without a foreign key, because
-- importing the menu again must not lose them.
CREATE TABLE fiscal_articles (
  item_id menu_id PRIMARY KEY,
  article_id text NOT NULL CHECK (article_id ~ '^[!-~]{1,64}$')
);

-- The bills that need a fiscal receipt, and how far each one is. Added in the
-- transaction that closes the bill, so none is ever forgotten.
CREATE TABLE fiscal_receipts (
  bill_id uuid PRIMARY KEY REFERENCES bills (id) ON DELETE RESTRICT,
  -- queued: the till has heard nothing.
  -- sending: the till may have heard. Never send it again without asking staff.
  -- created: the till has the sale, and tax confirmation is still to come.
  -- stopped: staff have to do something, which "problem" names.
  -- issued, byHand: done.
  status text NOT NULL DEFAULT 'queued' CHECK (
    status IN ('queued', 'sending', 'created', 'stopped', 'issued', 'byHand')
  ),
  problem text CHECK (
    problem IN (
      'credentials', 'unavailable', 'unconfirmed', 'articles', 'mixedPayment',
      'refused', 'unclear'
    )
  ),
  -- What the till said about the problem.
  problem_detail text CHECK (char_length(problem_detail) BETWEEN 1 AND 300),
  attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  next_attempt_at timestamptz NOT NULL DEFAULT now(),
  -- The till's id of the sale.
  till_id text CHECK (char_length(till_id) BETWEEN 1 AND 100),
  -- What the tax office asks for on a receipt: the issuer's code (ZOI) and the
  -- office's own (EOR).
  issuer_code text CHECK (char_length(issuer_code) BETWEEN 1 AND 100),
  office_code text CHECK (char_length(office_code) BETWEEN 1 AND 100),
  queued_at timestamptz NOT NULL DEFAULT now(),
  finished_at timestamptz,
  -- Who said that it was done by hand, or had it sent again.
  account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  CHECK (status <> 'stopped' OR problem IS NOT NULL),
  CHECK (status <> 'created' OR till_id IS NOT NULL),
  CHECK (
    status <> 'issued'
    OR (till_id IS NOT NULL AND issuer_code IS NOT NULL AND office_code IS NOT NULL)
  ),
  CHECK ((finished_at IS NOT NULL) = (status IN ('issued', 'byHand')))
);

CREATE INDEX fiscal_receipts_open_idx ON fiscal_receipts (next_attempt_at)
  WHERE status NOT IN ('issued', 'byHand');
CREATE INDEX fiscal_receipts_finished_at_idx ON fiscal_receipts (finished_at);
CREATE INDEX fiscal_receipts_account_id_idx ON fiscal_receipts (account_id);
