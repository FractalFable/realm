-- What the venue's till says it sold, day by day. That is everything that went
-- through the till, also what Tavern sent there, so never add it to Tavern's own
-- sales.
CREATE TABLE till_days (
  -- In the till's time zone.
  day date PRIMARY KEY,
  -- Which till this is from, so that days from a till that was set up by mistake
  -- are read again from the right one.
  till_hash bytea NOT NULL CHECK (octet_length(till_hash) = 32),
  currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  read_at timestamptz NOT NULL DEFAULT now(),
  -- Whether the till had sales, payments and hours for this day. If not, it may
  -- not have been ready, or the venue was closed.
  is_complete boolean NOT NULL
);

-- Amounts are in minor units, and below zero if more was cancelled than sold.
CREATE TABLE till_article_sales (
  day date NOT NULL REFERENCES till_days (day) ON DELETE CASCADE,
  article_id text NOT NULL CHECK (char_length(article_id) BETWEEN 1 AND 64),
  article_name text NOT NULL,
  quantity numeric(14, 3) NOT NULL,
  net_minor_units bigint NOT NULL,
  gross_minor_units bigint NOT NULL,
  PRIMARY KEY (day, article_id)
);

CREATE TABLE till_payments (
  day date NOT NULL REFERENCES till_days (day) ON DELETE CASCADE,
  method_id text NOT NULL CHECK (char_length(method_id) BETWEEN 1 AND 64),
  method_name text NOT NULL,
  gross_minor_units bigint NOT NULL,
  PRIMARY KEY (day, method_id)
);

CREATE TABLE till_hours (
  day date NOT NULL REFERENCES till_days (day) ON DELETE CASCADE,
  -- 18 is from 18:00 to 19:00 in the till's time zone.
  hour smallint NOT NULL CHECK (hour BETWEEN 0 AND 23),
  receipts integer NOT NULL,
  gross_minor_units bigint NOT NULL,
  PRIMARY KEY (day, hour)
);
