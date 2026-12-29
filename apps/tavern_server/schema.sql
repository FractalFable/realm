-- The whole schema after all migrations, for reading. A test compares the two,
-- so change this file together with every new migration.

-- From packages/realm_auth.

-- Who can sign in. What an app knows about a person beyond this (such as a
-- display name) goes in the app's own table. Accounts are disabled, not deleted.
CREATE TABLE accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- Printable ASCII in lower case, so that one address is always one account.
  email text NOT NULL UNIQUE
    CHECK (email ~ '^[!-?\[-~]+@[!-?\[-~]+$' AND char_length(email) <= 254),
  role text NOT NULL CHECK (role IN ('admin', 'member')),
  -- NULL until the person opens their link and picks a password.
  password_hash text CHECK (password_hash LIKE '$argon2id$%'),
  created_at timestamptz NOT NULL DEFAULT now(),
  disabled_at timestamptz
);

-- The browser holds the random session id. Here is only its SHA-256 hash, so
-- a leaked backup signs nobody in.
CREATE TABLE sessions (
  id_hash bytea PRIMARY KEY CHECK (octet_length(id_hash) = 32),
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL,
  last_used_at timestamptz NOT NULL,
  expires_at timestamptz NOT NULL CHECK (expires_at > created_at),
  -- Set while an admin has confirmed their password for admin actions.
  elevated_at timestamptz,
  elevated_last_used_at timestamptz,
  CHECK ((elevated_at IS NULL) = (elevated_last_used_at IS NULL))
);

CREATE INDEX sessions_account_id_idx ON sessions (account_id);

-- Browsers that an account signed in from before. This signs nobody in. It
-- only keeps strangers' failed attempts from locking out the real person.
-- A shared tablet has one row for everyone who uses it.
CREATE TABLE known_devices (
  token_hash bytea NOT NULL CHECK (octet_length(token_hash) = 32),
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  expires_at timestamptz NOT NULL,
  PRIMARY KEY (token_hash, account_id)
);

CREATE INDEX known_devices_account_id_idx ON known_devices (account_id);

-- Links that work once. Using one deletes its row.
CREATE TABLE one_time_tokens (
  token_hash bytea PRIMARY KEY CHECK (octet_length(token_hash) = 32),
  purpose text NOT NULL CHECK (purpose IN ('setup', 'invite')),
  -- UNIQUE: a new invite has to replace the previous one.
  account_id uuid UNIQUE REFERENCES accounts (id) ON DELETE CASCADE,
  expires_at timestamptz NOT NULL,
  -- The setup link creates its account. An invite belongs to one.
  CHECK ((purpose = 'invite') = (account_id IS NOT NULL))
);

CREATE UNIQUE INDEX one_time_tokens_setup_idx ON one_time_tokens (purpose)
  WHERE purpose = 'setup';

-- At most one row. Without it, the defaults here apply.
CREATE TABLE auth_settings (
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  idle_minutes integer NOT NULL DEFAULT 30 CHECK (idle_minutes BETWEEN 5 AND 120)
);

-- From this server.

-- An id that is not blank. The characters are what trim() in Dart removes.
CREATE DOMAIN menu_id AS text CHECK (
  VALUE ~ '[^\s\u0085\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff]'
);

-- Text per language, such as {"en": "Soup", "sl": "Juha"}. Same rules as
-- LocalizedText in tavern_core: at least one language, and no blank text.
-- "strict" matters: without it, {"en": ["Soup"]} would pass.
CREATE DOMAIN localized_text AS jsonb CHECK (
  jsonb_typeof(VALUE) = 'object'
  AND VALUE <> '{}'
  AND NOT jsonb_path_exists(VALUE, 'strict $.* ? (@.type() != "string" || @ like_regex "^[\\s\u0085\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff]*$")')
  AND NOT jsonb_path_exists(VALUE, 'strict $.keyvalue() ? (!(@.key like_regex "^[a-z]{2,3}(-[A-Z]{2})?$"))')
);

-- At most one row, so that every price on the menu has the same currency.
CREATE TABLE menu_currency (
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  code text NOT NULL UNIQUE CHECK (code ~ '^[A-Z]{3}$')
);

CREATE TABLE menu_categories (
  id menu_id PRIMARY KEY,
  position integer NOT NULL,
  name localized_text NOT NULL,
  -- Who makes what is in it: the names of PrepStation in tavern_core.
  station text NOT NULL DEFAULT 'bar'
    CHECK (station IN ('bar', 'kitchen'))
);

CREATE TABLE menu_items (
  id menu_id PRIMARY KEY,
  category_id menu_id NOT NULL REFERENCES menu_categories (id) ON DELETE RESTRICT,
  position integer NOT NULL,
  name localized_text NOT NULL,
  description localized_text,
  price_minor_units bigint NOT NULL CHECK (price_minor_units >= 0),
  currency_code text NOT NULL REFERENCES menu_currency (code) ON DELETE RESTRICT,
  -- The names of Allergen in tavern_core (EU 1169/2011, Annex II).
  allergens text[] NOT NULL CHECK (
    array_position(allergens, NULL) IS NULL
    AND allergens <@ ARRAY[
      'gluten', 'crustaceans', 'eggs', 'fish', 'peanuts', 'soybeans', 'milk',
      'nuts', 'celery', 'mustard', 'sesame', 'sulphites', 'lupin', 'molluscs'
    ]
  ),
  is_available boolean NOT NULL DEFAULT true
);

CREATE INDEX menu_items_category_id_idx ON menu_items (category_id);
CREATE INDEX menu_items_currency_code_idx ON menu_items (currency_code);

-- What guests can choose about an item, such as the milk or an extra. Many items
-- can share a group.
CREATE TABLE menu_option_groups (
  id menu_id PRIMARY KEY,
  position integer NOT NULL,
  name localized_text NOT NULL,
  -- How many options a guest has to pick, and how many they can.
  min_choices integer NOT NULL CHECK (min_choices >= 0),
  max_choices integer NOT NULL CHECK (max_choices >= 1),
  CHECK (min_choices <= max_choices)
);

CREATE TABLE menu_options (
  id menu_id PRIMARY KEY,
  group_id menu_id NOT NULL REFERENCES menu_option_groups (id) ON DELETE CASCADE,
  position integer NOT NULL,
  name localized_text NOT NULL,
  -- Comes on top of the price of the item.
  price_minor_units bigint NOT NULL CHECK (price_minor_units >= 0),
  currency_code text NOT NULL REFERENCES menu_currency (code) ON DELETE RESTRICT,
  -- Besides those of the item. The same names as there.
  allergens text[] NOT NULL CHECK (
    array_position(allergens, NULL) IS NULL
    AND allergens <@ ARRAY[
      'gluten', 'crustaceans', 'eggs', 'fish', 'peanuts', 'soybeans', 'milk',
      'nuts', 'celery', 'mustard', 'sesame', 'sulphites', 'lupin', 'molluscs'
    ]
  ),
  is_available boolean NOT NULL DEFAULT true
);

CREATE INDEX menu_options_group_id_idx ON menu_options (group_id);
CREATE INDEX menu_options_currency_code_idx ON menu_options (currency_code);

CREATE TABLE menu_item_option_groups (
  item_id menu_id NOT NULL REFERENCES menu_items (id) ON DELETE CASCADE,
  group_id menu_id NOT NULL REFERENCES menu_option_groups (id) ON DELETE CASCADE,
  position integer NOT NULL,
  PRIMARY KEY (item_id, group_id)
);

CREATE INDEX menu_item_option_groups_group_id_idx
  ON menu_item_option_groups (group_id);

-- Text that is not blank. Same characters as in menu_id.
CREATE DOMAIN filled_text AS text CHECK (
  VALUE ~ '[^\s\u0085\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff]'
);

-- When a period starts and ends, in minutes since the start of day 0. Closing
-- at or before the opening time means the next day.
CREATE FUNCTION opening_minutes(day integer, opens_at integer, closes_at integer)
RETURNS int8range LANGUAGE sql IMMUTABLE STRICT AS $$
  SELECT int8range(
    day * 1440::bigint + opens_at,
    day * 1440::bigint + closes_at
      + CASE WHEN closes_at <= opens_at THEN 1440 ELSE 0 END
  )
$$;

-- What the operator says about the venue. At most one row: one server, one venue.
CREATE TABLE venue (
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  name filled_text NOT NULL,
  -- ARGB, not fully transparent, as in AppBranding in realm_core.
  primary_color_argb bigint NOT NULL
    CHECK (primary_color_argb BETWEEN 16777216 AND 4294967295),
  tagline filled_text,
  logo_url text CHECK (
    logo_url ~ '^https?://[A-Za-z0-9.-]+(:([1-9]\d{0,3}|[1-5]\d{4}|6[0-4]\d{3}|65[0-4]\d\d|655[0-2]\d|6553[0-5]))?([/?#]\S*)?$'
  )
);

-- Hours of a normal week, in the venue's local time. Day 1 is Monday. A day
-- without a row is closed.
CREATE TABLE opening_periods (
  weekday integer NOT NULL CHECK (weekday BETWEEN 1 AND 7),
  opens_at integer NOT NULL CHECK (opens_at BETWEEN 0 AND 1439),
  closes_at integer NOT NULL CHECK (closes_at BETWEEN 0 AND 1439),
  PRIMARY KEY (weekday, opens_at),
  -- No two at the same time, also when Sunday night runs into Monday.
  CONSTRAINT opening_periods_overlap EXCLUDE USING gist (
    int8multirange(
      opening_minutes(weekday - 1, opens_at, closes_at) * int8range(0, 10080),
      int8range(0, greatest(
        upper(opening_minutes(weekday - 1, opens_at, closes_at)) - 10080, 0
      ))
    ) WITH &&
  )
);

-- Dates with other hours, such as a holiday. Without periods, closed all day.
CREATE TABLE special_days (
  day date PRIMARY KEY CHECK (day BETWEEN '2000-01-01' AND '9999-12-31'),
  note localized_text
);

CREATE TABLE special_periods (
  day date NOT NULL REFERENCES special_days (day) ON DELETE CASCADE,
  opens_at integer NOT NULL CHECK (opens_at BETWEEN 0 AND 1439),
  closes_at integer NOT NULL CHECK (closes_at BETWEEN 0 AND 1439),
  PRIMARY KEY (day, opens_at),
  CONSTRAINT special_periods_overlap EXCLUDE USING gist (
    opening_minutes(day - date '2000-01-01', opens_at, closes_at) WITH &&
  )
);

-- What Tavern knows about a staff member. Sign-in details are in accounts,
-- which realm_auth owns and creates first.
CREATE TABLE staff_profiles (
  account_id uuid PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
  display_name filled_text NOT NULL CHECK (char_length(display_name) <= 80)
);

-- Sorts table 2 before table 10.
CREATE COLLATION natural_order (provider = icu, locale = 'und-u-kn-true');

-- The venue's tables. Whoever has a table's code can order to it, so the code
-- is random. It is stored as it is, because admins print it again.
CREATE TABLE venue_tables (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name filled_text NOT NULL CHECK (char_length(name) <= 40),
  -- Where it stands, such as the terrace. NULL if the venue has no zones.
  zone filled_text CHECK (char_length(zone) <= 40),
  code text NOT NULL UNIQUE
    CHECK (code ~ '^[A-Za-z0-9_-]{12,64}$' AND code !~ '^[0-9]+$'),
  -- Where it is on the floor plan of its zone, in cells: TableSpot in
  -- tavern_core. All NULL if it is not on the plan.
  plan_x smallint,
  plan_y smallint,
  plan_width smallint,
  plan_height smallint,
  plan_shape text,
  CONSTRAINT venue_tables_name_key UNIQUE NULLS NOT DISTINCT (zone, name),
  CONSTRAINT venue_tables_plan_check CHECK (
    num_nulls(plan_x, plan_y, plan_width, plan_height, plan_shape) = 5
    OR (
      num_nulls(plan_x, plan_y, plan_width, plan_height, plan_shape) = 0
      AND plan_width BETWEEN 2 AND 8 AND plan_height BETWEEN 2 AND 8
      AND plan_x BETWEEN 0 AND 24 - plan_width
      AND plan_y BETWEEN 0 AND 16 - plan_height
      AND plan_shape IN ('rectangle', 'round')
    )
  )
);

-- What a table has ordered until it pays.
CREATE TABLE bills (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  table_id uuid REFERENCES venue_tables (id) ON DELETE SET NULL,
  currency_code text NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
  opened_at timestamptz NOT NULL DEFAULT now(),
  closed_at timestamptz CHECK (closed_at >= opened_at),
  -- A takeaway order has a bill of its own, which never has a table. The name
  -- of the guest who collects it is in orders.table_name.
  is_takeaway boolean NOT NULL DEFAULT false,
  -- So a table with an open bill cannot be deleted.
  CONSTRAINT bills_open_table CHECK (
    table_id IS NOT NULL OR closed_at IS NOT NULL OR is_takeaway
  ),
  CONSTRAINT bills_takeaway_table CHECK (NOT is_takeaway OR table_id IS NULL)
);

CREATE INDEX bills_table_id_idx ON bills (table_id);
CREATE UNIQUE INDEX bills_one_open_idx ON bills (table_id)
  WHERE closed_at IS NULL;
-- To list the bills that were paid last.
CREATE INDEX bills_closed_at_idx ON bills (closed_at, id)
  WHERE closed_at IS NOT NULL;

CREATE TABLE orders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- Short, for talking about it. Numbers can be missing.
  number bigint GENERATED ALWAYS AS IDENTITY UNIQUE,
  bill_id uuid NOT NULL REFERENCES bills (id) ON DELETE RESTRICT,
  -- Copies from when the order came in, because tables are renamed and deleted.
  table_name filled_text NOT NULL,
  table_zone filled_text,
  -- The guest's app has the token. Here is only its SHA-256 hash.
  token_hash bytea NOT NULL UNIQUE CHECK (octet_length(token_hash) = 32),
  status text NOT NULL DEFAULT 'placed' CHECK (
    status IN ('placed', 'accepted', 'ready', 'served', 'cancelled')
  ),
  note filled_text CHECK (char_length(note) <= 300),
  placed_at timestamptz NOT NULL DEFAULT now(),
  -- The staff member who took the order. Empty if a guest placed it.
  taken_by uuid REFERENCES accounts (id) ON DELETE SET NULL
);

CREATE INDEX orders_bill_id_idx ON orders (bill_id);
CREATE INDEX orders_taken_by_idx ON orders (taken_by)
  WHERE taken_by IS NOT NULL;
CREATE INDEX orders_open_idx ON orders (number)
  WHERE status NOT IN ('served', 'cancelled');

-- The names and prices are copies, because the menu changes. The currency is
-- on the bill.
CREATE TABLE order_lines (
  order_id uuid NOT NULL REFERENCES orders (id) ON DELETE CASCADE,
  position integer NOT NULL,
  item_id menu_id NOT NULL,
  name localized_text NOT NULL,
  quantity integer NOT NULL CHECK (quantity BETWEEN 1 AND 50),
  unit_price_minor_units bigint NOT NULL CHECK (unit_price_minor_units >= 0),
  station text NOT NULL DEFAULT 'bar'
    CHECK (station IN ('bar', 'kitchen')),
  -- What the guest picked, such as [{"id": "oat", "name": {"en": "Oat milk"},
  -- "priceMinorUnits": 40}]. The unit price has these prices in it already.
  options jsonb NOT NULL DEFAULT '[]' CHECK (jsonb_typeof(options) = 'array'),
  -- What one piece would have cost without a discount, or NULL if there was
  -- none. It is only to show. unit_price_minor_units is what counts.
  full_price_minor_units bigint,
  -- What staff have taken off, in percent. Then the line has what one piece cost
  -- before that, and unit_price_minor_units is what is left.
  percent_off integer CHECK (percent_off BETWEEN 1 AND 100),
  ordered_price_minor_units bigint,
  PRIMARY KEY (order_id, position),
  CONSTRAINT order_lines_full_price
    CHECK (full_price_minor_units > unit_price_minor_units),
  CONSTRAINT order_lines_discount CHECK (
    (percent_off IS NULL) = (ordered_price_minor_units IS NULL)
    AND ordered_price_minor_units >= unit_price_minor_units
  )
);

-- Who moved an order on, and when. Rows are only added.
CREATE TABLE order_status_changes (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id uuid NOT NULL REFERENCES orders (id) ON DELETE CASCADE,
  status text NOT NULL CHECK (
    status IN ('accepted', 'ready', 'served', 'cancelled')
  ),
  account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  changed_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX order_status_changes_order_id_idx
  ON order_status_changes (order_id);
CREATE INDEX order_status_changes_account_id_idx
  ON order_status_changes (account_id);

-- What staff have taken off orders, such as after a mistake. Rows are only added.
-- The line in order_lines has only what is left, and goes away with the last
-- piece, so everything that adds up order_lines is right without this table.
CREATE TABLE order_removals (
  order_id uuid NOT NULL REFERENCES orders (id) ON DELETE CASCADE,
  position integer NOT NULL,
  -- How many there were before.
  seen integer NOT NULL CHECK (seen BETWEEN 1 AND 50),
  quantity integer NOT NULL CHECK (quantity BETWEEN 1 AND seen),
  -- Copies of what the line had.
  item_id menu_id NOT NULL,
  name localized_text NOT NULL,
  unit_price_minor_units bigint NOT NULL CHECK (unit_price_minor_units >= 0),
  options jsonb NOT NULL CHECK (jsonb_typeof(options) = 'array'),
  account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  removed_at timestamptz NOT NULL DEFAULT now(),
  -- A line only ever gets shorter, so the same removal cannot happen twice.
  PRIMARY KEY (order_id, position, seen)
);

CREATE INDEX order_removals_account_id_idx ON order_removals (account_id);

-- Who gave which discount. Rows are only added.
CREATE TABLE order_discounts (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  -- The line can go away later, when staff remove all of it.
  order_id uuid NOT NULL REFERENCES orders (id) ON DELETE CASCADE,
  position integer NOT NULL,
  -- 0 takes an earlier discount back.
  percent_off integer NOT NULL CHECK (percent_off BETWEEN 0 AND 100),
  quantity integer NOT NULL CHECK (quantity BETWEEN 1 AND 50),
  -- What one piece cost before and after.
  old_price_minor_units bigint NOT NULL CHECK (old_price_minor_units >= 0),
  new_price_minor_units bigint NOT NULL CHECK (new_price_minor_units >= 0),
  account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  given_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX order_discounts_order_id_idx ON order_discounts (order_id);
CREATE INDEX order_discounts_account_id_idx ON order_discounts (account_id);

-- Kinds of shift that the venue often has. They only fill in the form for a new
-- shift, so nothing refers to them.
CREATE TABLE shift_types (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name filled_text NOT NULL UNIQUE CHECK (char_length(name) <= 40),
  -- Minutes since midnight. Ending at or before the start means the next day.
  starts_at integer NOT NULL CHECK (starts_at BETWEEN 0 AND 1439),
  ends_at integer NOT NULL CHECK (ends_at BETWEEN 0 AND 1439)
);

-- So that a constraint can compare accounts without an extension.
CREATE TYPE uuid_range AS RANGE (subtype = uuid);

-- Who works when, in the venue's local time.
CREATE TABLE shifts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  day date NOT NULL CHECK (day BETWEEN '2000-01-01' AND '9999-12-31'),
  name filled_text CHECK (char_length(name) <= 40),
  starts_at integer NOT NULL CHECK (starts_at BETWEEN 0 AND 1439),
  ends_at integer NOT NULL CHECK (ends_at BETWEEN 0 AND 1439),
  -- Nobody works twice at the same time.
  CONSTRAINT shifts_overlap EXCLUDE USING gist (
    uuid_range(account_id, account_id, '[]') WITH &&,
    opening_minutes(day - date '2000-01-01', starts_at, ends_at) WITH &&
  )
);

CREATE INDEX shifts_day_idx ON shifts (day);
CREATE INDEX shifts_account_id_idx ON shifts (account_id);

-- The id that every saved API key is bound to, so that a key copied from
-- another venue's database does not open. It never changes.
CREATE TABLE integration_vault (
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  venue_id uuid NOT NULL DEFAULT gen_random_uuid()
);

-- The API keys that admins entered, encrypted by realm_vault. The master key is
-- never in the database.
CREATE TABLE integration_credentials (
  provider text PRIMARY KEY CHECK (
    provider IN ('aiLlm', 'payments', 'posFiscal', 'email', 'sms')
  ),
  master_key_version integer NOT NULL CHECK (master_key_version > 0),
  wrapped_key bytea NOT NULL CHECK (octet_length(wrapped_key) = 72),
  -- 40 bytes more than the API key.
  ciphertext bytea NOT NULL CHECK (octet_length(ciphertext) BETWEEN 41 AND 4136),
  -- The last characters. NULL if the key is too short to show any.
  key_hint text CHECK (key_hint ~ '^\.\.\.[!-~]{4}$'),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Who saved or deleted an API key, and when. Rows are only added.
CREATE TABLE integration_credential_changes (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  provider text NOT NULL,
  change text NOT NULL CHECK (change IN ('saved', 'deleted')),
  account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  changed_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX integration_credential_changes_account_id_idx
  ON integration_credential_changes (account_id);

-- Money that was paid for a bill, and money that went back, as rows with a
-- negative amount. The currency is on the bill.
CREATE TABLE payment_events (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  -- Made by the staff app, so that sending a payment again adds nothing.
  key text NOT NULL UNIQUE CHECK (key ~ '^[A-Za-z0-9_-]{22}$'),
  bill_id uuid NOT NULL REFERENCES bills (id) ON DELETE RESTRICT,
  method text NOT NULL CHECK (method IN ('cash', 'card', 'online')),
  amount_minor_units bigint NOT NULL,
  -- Who took it or gave it back, or NULL for online payments. Accounts are
  -- disabled, not deleted.
  account_id uuid REFERENCES accounts (id) ON DELETE RESTRICT,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  -- payment: a guest paid.
  -- undo: the payment never happened, such as after a wrong tap. The guest
  -- owes the money again.
  -- refund: the guest got money back for a bill that stays paid.
  kind text NOT NULL DEFAULT 'payment'
    CONSTRAINT payment_events_kind_check
    CHECK (kind IN ('payment', 'undo', 'refund')),
  -- The payment that an undo or a refund is about.
  payment_id bigint REFERENCES payment_events (id) ON DELETE RESTRICT,
  -- Why there was a refund.
  reason text
    CONSTRAINT payment_events_reason_check
    CHECK (char_length(reason) BETWEEN 1 AND 200),
  CONSTRAINT payment_events_amount_minor_units_check CHECK (
    CASE kind WHEN 'payment' THEN amount_minor_units > 0
      ELSE amount_minor_units < 0 END
  ),
  -- Nobody takes what guests pay online, but somebody always gives it back.
  CONSTRAINT payment_events_account_check CHECK (
    (method = 'online' AND kind = 'payment') = (account_id IS NULL)
  ),
  CONSTRAINT payment_events_payment_id_check CHECK (
    (kind = 'payment') = (payment_id IS NULL)
  ),
  CONSTRAINT payment_events_refund_reason_check CHECK (
    (kind = 'refund') = (reason IS NOT NULL)
  )
);

CREATE INDEX payment_events_bill_id_idx ON payment_events (bill_id);
CREATE INDEX payment_events_account_id_idx ON payment_events (account_id);
CREATE INDEX payment_events_payment_id_idx ON payment_events (payment_id);
CREATE UNIQUE INDEX payment_events_one_undo_idx ON payment_events (payment_id)
  WHERE kind = 'undo';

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

-- When a guest called the staff to their table.
CREATE TABLE table_calls (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  table_id uuid NOT NULL REFERENCES venue_tables (id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('waiter', 'bill')),
  called_at timestamptz NOT NULL DEFAULT now(),
  -- NULL while the guest is still waiting.
  finished_at timestamptz CHECK (finished_at >= called_at),
  finished_by uuid REFERENCES accounts (id) ON DELETE SET NULL,
  CHECK (finished_by IS NULL OR finished_at IS NOT NULL)
);

CREATE INDEX table_calls_table_id_idx ON table_calls (table_id);
CREATE INDEX table_calls_finished_by_idx ON table_calls (finished_by);
-- Pressing the button twice is one call.
CREATE UNIQUE INDEX table_calls_one_open_idx ON table_calls (table_id, kind)
  WHERE finished_at IS NULL;

-- The stations that have made their part of an order.
CREATE TABLE order_finished_parts (
  order_id uuid NOT NULL REFERENCES orders (id) ON DELETE CASCADE,
  station text NOT NULL CHECK (station IN ('bar', 'kitchen')),
  account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  finished_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (order_id, station)
);

CREATE INDEX order_finished_parts_account_id_idx
  ON order_finished_parts (account_id);

-- Whether the venue's till makes a fiscal receipt for each bill that closes, and
-- what the till calls the ways to pay. One row.
CREATE TABLE fiscal_settings (
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  -- Bills that close while this is off never get a receipt from here.
  is_on boolean NOT NULL DEFAULT false,
  cash_method_id text CHECK (cash_method_id ~ '^[!-~]{1,64}$'),
  card_method_id text CHECK (card_method_id ~ '^[!-~]{1,64}$'),
  -- For money that guests paid online. Without it, bills with such payments wait
  -- for staff.
  online_method_id text CHECK (online_method_id ~ '^[!-~]{1,64}$'),
  CHECK (
    NOT is_on OR (cash_method_id IS NOT NULL AND card_method_id IS NOT NULL)
  )
);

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
  -- When the till got the sale. A receipt can be finished on a later day. Empty
  -- for older receipts, and for those that staff made by hand.
  accepted_at timestamptz,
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
  -- From the receipt that was cancelled, or when staff had finished it by hand.
  -- Empty for refunds, and for what was cancelled before there was this column.
  accepted_at timestamptz,
  CHECK (done_by IS NULL OR done_at IS NOT NULL)
);

CREATE INDEX fiscal_corrections_bill_id_idx ON fiscal_corrections (bill_id);
CREATE INDEX fiscal_corrections_done_by_idx ON fiscal_corrections (done_by);
CREATE INDEX fiscal_corrections_open_idx ON fiscal_corrections (id)
  WHERE done_at IS NULL;

-- The key that this server signs its notifications with, encrypted by
-- realm_vault. The server makes it by itself. At most one row.
CREATE TABLE push_sender_key (
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  master_key_version integer NOT NULL CHECK (master_key_version > 0),
  wrapped_key bytea NOT NULL CHECK (octet_length(wrapped_key) = 72),
  ciphertext bytea NOT NULL CHECK (octet_length(ciphertext) BETWEEN 41 AND 4136)
);

-- The browsers that get notifications. Each belongs to a session and goes away
-- with it: when the person signs out, and when an admin locks them out.
CREATE TABLE push_subscriptions (
  session_id_hash bytea PRIMARY KEY
    REFERENCES sessions (id_hash) ON DELETE CASCADE,
  endpoint text NOT NULL UNIQUE CHECK (char_length(endpoint) <= 1024),
  p256dh text NOT NULL CHECK (char_length(p256dh) <= 100),
  auth text NOT NULL CHECK (char_length(auth) <= 100)
);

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

-- How staff make things. Admins write these down.
CREATE TABLE recipes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name filled_text NOT NULL CHECK (char_length(name) <= 120),
  -- The item on the menu that this makes, or NULL. Without a foreign key,
  -- because importing the menu again must not lose it.
  item_id menu_id,
  -- How much it makes, such as "4 portions".
  makes filled_text CHECK (char_length(makes) <= 60),
  -- One line of text each, in order.
  ingredients text[] NOT NULL CHECK (
    cardinality(ingredients) BETWEEN 1 AND 60
    AND array_position(ingredients, NULL) IS NULL
  ),
  steps text[] NOT NULL CHECK (
    cardinality(steps) <= 40 AND array_position(steps, NULL) IS NULL
  ),
  CONSTRAINT recipes_name_key UNIQUE (name)
);

-- What the venue counts. Optional: without rows, orders change nothing here.
CREATE TABLE stock_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name filled_text NOT NULL CONSTRAINT stock_items_name_key UNIQUE
    CHECK (char_length(name) <= 60),
  -- What a full keg or bottle holds. NULL for what is sold by the piece.
  container_ml integer CHECK (container_ml BETWEEN 1 AND 1000000),
  -- Pieces, or full containers besides the open one. Both numbers are
  -- estimates, and negative if guests ordered more than anybody counted.
  in_stock integer NOT NULL DEFAULT 0,
  open_ml integer NOT NULL DEFAULT 0,
  low_at integer NOT NULL CHECK (low_at >= 0),
  -- Who delivers it, and how many there should be after that. Both are for the
  -- shopping list, and NULL until an admin says so. The server checks that
  -- fill_to is above low_at. The database does not, because an older app can
  -- still raise low_at alone.
  supplier text CHECK (char_length(supplier) BETWEEN 1 AND 60),
  fill_to integer CHECK (fill_to BETWEEN 1 AND 100000),
  CHECK (container_ml IS NOT NULL OR open_ml = 0)
);

-- What one serving of an item on the menu takes, in pieces or millilitres. The
-- item is not a foreign key, because importing a menu deletes every item and
-- adds it again.
CREATE TABLE stock_uses (
  stock_id uuid NOT NULL REFERENCES stock_items (id) ON DELETE CASCADE,
  item_id menu_id NOT NULL,
  amount integer NOT NULL CHECK (amount BETWEEN 1 AND 10000),
  -- Whether the item is sold out because this ran out, and not because
  -- somebody said so.
  made_sold_out boolean NOT NULL DEFAULT false,
  PRIMARY KEY (stock_id, item_id)
);

CREATE INDEX stock_uses_item_id_idx ON stock_uses (item_id);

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

-- Every change of a level, as differences. Rows are only added.
CREATE TABLE stock_changes (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  stock_id uuid NOT NULL REFERENCES stock_items (id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (
    kind IN ('sold', 'removed', 'returned', 'counted', 'received', 'opened')
  ),
  in_stock integer NOT NULL,
  open_ml integer NOT NULL,
  order_id uuid REFERENCES orders (id) ON DELETE CASCADE,
  account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  changed_at timestamptz NOT NULL DEFAULT now(),
  CHECK ((kind IN ('sold', 'removed', 'returned')) = (order_id IS NOT NULL))
);

-- An order takes from each thing once, and gives it back once. Before that,
-- staff can take off parts of it.
CREATE UNIQUE INDEX stock_changes_order_key
  ON stock_changes (order_id, stock_id, kind) WHERE kind <> 'removed';
CREATE INDEX stock_changes_order_id_idx ON stock_changes (order_id)
  WHERE order_id IS NOT NULL;

CREATE INDEX stock_changes_stock_id_idx ON stock_changes (stock_id, id);
CREATE INDEX stock_changes_account_id_idx ON stock_changes (account_id);

-- What happens at the venue, in its local time.
CREATE TABLE venue_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title localized_text NOT NULL,
  description localized_text,
  day date NOT NULL CHECK (day BETWEEN '2000-01-01' AND '9999-12-31'),
  -- Minutes since midnight. Ending at or before the start means the next day,
  -- and NULL that nobody knows.
  starts_at integer NOT NULL CHECK (starts_at BETWEEN 0 AND 1439),
  ends_at integer CHECK (ends_at BETWEEN 0 AND 1439),
  -- Whether guests can see it.
  is_published boolean NOT NULL
);

CREATE INDEX venue_events_day_idx ON venue_events (day);

-- Photos that belong together.
CREATE TABLE galleries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  position bigint GENERATED ALWAYS AS IDENTITY,
  title localized_text NOT NULL,
  is_published boolean NOT NULL
);

-- JPEG files without anything but the picture. Each belongs to one event or
-- one gallery, and goes with it.
CREATE TABLE photos (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  position bigint GENERATED ALWAYS AS IDENTITY,
  -- An event has at most one.
  event_id uuid CONSTRAINT photos_event_id_key UNIQUE
    REFERENCES venue_events (id) ON DELETE CASCADE,
  gallery_id uuid REFERENCES galleries (id) ON DELETE CASCADE,
  width integer NOT NULL CHECK (width > 0),
  height integer NOT NULL CHECK (height > 0),
  file bytea NOT NULL CHECK (octet_length(file) BETWEEN 1 AND 1048576),
  -- The same photo with few pixels.
  small_file bytea NOT NULL CHECK (
    octet_length(small_file) BETWEEN 1 AND 102400
  ),
  CHECK (num_nonnulls(event_id, gallery_id) = 1)
);

CREATE INDEX photos_gallery_id_idx ON photos (gallery_id, position);

-- They are compressed already.
ALTER TABLE photos
  ALTER COLUMN file SET STORAGE EXTERNAL,
  ALTER COLUMN small_file SET STORAGE EXTERNAL;

-- What guests have to type to order at a table, if the venue wants that. Staff
-- write it on a board, so it is no secret in the venue.
CREATE TABLE venue_code (
  -- There is only one.
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  -- VenueCode in tavern_core.
  code text NOT NULL CHECK (code ~ '^[2-9CDFGHJKMNPQRTVWXY]{4}$'),
  changed_at timestamptz NOT NULL DEFAULT now()
);

-- What the venue can ask in a quiz.
CREATE TABLE trivia_questions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  position bigint GENERATED ALWAYS AS IDENTITY,
  question localized_text NOT NULL,
  -- A list of localized texts.
  answers jsonb NOT NULL CHECK (
    jsonb_typeof(answers) = 'array'
    AND jsonb_array_length(answers) BETWEEN 2 AND 4
  ),
  -- The place of the right answer, from 0.
  correct integer NOT NULL,
  -- NULL if no quiz had it yet.
  last_asked_at timestamptz,
  CHECK (correct >= 0 AND correct < jsonb_array_length(answers))
);

-- A quiz: the one that is on, or the last one.
CREATE TABLE trivia_games (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  phase text NOT NULL DEFAULT 'lobby'
    CHECK (phase IN ('lobby', 'question', 'reveal', 'finished')),
  -- The question it is at, from 1, or 0 in the lobby.
  number integer NOT NULL DEFAULT 0 CHECK (number >= 0),
  -- When it came to this phase of this question. Answers count from here.
  phase_at timestamptz NOT NULL DEFAULT now(),
  -- How long tables have for each question.
  seconds integer NOT NULL CHECK (seconds > 0),
  CHECK ((number = 0) = (phase = 'lobby'))
);

-- Only one can be on.
CREATE UNIQUE INDEX trivia_games_one_open_idx ON trivia_games ((true))
  WHERE phase <> 'finished';

-- The questions of a quiz, copied, so that admins can change theirs meanwhile.
CREATE TABLE trivia_rounds (
  game_id uuid NOT NULL REFERENCES trivia_games (id) ON DELETE CASCADE,
  number integer NOT NULL CHECK (number > 0),
  question_id uuid REFERENCES trivia_questions (id) ON DELETE SET NULL,
  question localized_text NOT NULL,
  answers jsonb NOT NULL,
  correct integer NOT NULL,
  PRIMARY KEY (game_id, number)
);

CREATE INDEX trivia_rounds_question_id_idx ON trivia_rounds (question_id);

-- The tables that play. Each is a team.
CREATE TABLE trivia_teams (
  game_id uuid NOT NULL REFERENCES trivia_games (id) ON DELETE CASCADE,
  table_id uuid NOT NULL REFERENCES venue_tables (id) ON DELETE CASCADE,
  PRIMARY KEY (game_id, table_id)
);

CREATE INDEX trivia_teams_table_id_idx ON trivia_teams (table_id);

-- The first answer of each table to each question.
CREATE TABLE trivia_answers (
  game_id uuid NOT NULL,
  number integer NOT NULL,
  table_id uuid NOT NULL,
  answer integer NOT NULL CHECK (answer >= 0),
  -- 0 if it is wrong.
  points integer NOT NULL CHECK (points >= 0),
  PRIMARY KEY (game_id, table_id, number),
  FOREIGN KEY (game_id, table_id)
    REFERENCES trivia_teams (game_id, table_id) ON DELETE CASCADE,
  FOREIGN KEY (game_id, number)
    REFERENCES trivia_rounds (game_id, number) ON DELETE CASCADE
);

CREATE INDEX trivia_answers_round_idx ON trivia_answers (game_id, number);

-- Has a row while staff have paused takeaway. Guests cannot order without a
-- table then.
CREATE TABLE takeaway_pause (
  -- There is only one.
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  paused_at timestamptz NOT NULL DEFAULT now()
);

-- Songs that guests want to hear. Rows go away once they no longer count, see
-- songRequestLifetime in tavern_core.
CREATE TABLE song_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  table_id uuid NOT NULL REFERENCES venue_tables (id) ON DELETE CASCADE,
  title text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 80),
  -- NULL if the guest did not say.
  artist text CHECK (char_length(artist) BETWEEN 1 AND 80),
  status text NOT NULL DEFAULT 'waiting'
    CHECK (status IN ('waiting', 'played', 'declined')),
  requested_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX song_requests_table_id_idx ON song_requests (table_id);

-- When the newest backup was made, for the admins. The backup service writes it,
-- see deploy/tavern/backup.sh. Without a row, there is none.
CREATE TABLE last_backup (
  -- There is only one.
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  made_at timestamptz NOT NULL
);

-- When this database was last restored from a backup. Only the backup service
-- writes it, see deploy/tavern/backup.sh. It creates the table itself if the
-- backup is from before there was one. Without a row, there was no restore.
CREATE TABLE last_restore (
  -- There is only one.
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  restored_at timestamptz NOT NULL
);

-- The logo that an admin uploaded, if any. It wins over the address in venue.
CREATE TABLE venue_logo (
  -- There is only one.
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  -- Another logo has another id, so that browsers can keep each for long.
  id uuid NOT NULL,
  -- A PNG file without anything but the picture.
  file bytea NOT NULL CHECK (octet_length(file) BETWEEN 1 AND 262144)
);

-- It is compressed already.
ALTER TABLE venue_logo ALTER COLUMN file SET STORAGE EXTERNAL;

-- What staff have to do again and again, such as before opening.
CREATE TABLE checklists (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name filled_text NOT NULL CONSTRAINT checklists_name_key UNIQUE
    CHECK (char_length(name) <= 60),
  -- One line of text each, in order.
  tasks text[] NOT NULL CHECK (
    cardinality(tasks) BETWEEN 1 AND 60
    AND array_position(tasks, NULL) IS NULL
  ),
  -- The days that it starts on, from 1 for Monday to 7 for Sunday.
  days integer[] NOT NULL CHECK (
    cardinality(days) BETWEEN 1 AND 7 AND days <@ ARRAY[1, 2, 3, 4, 5, 6, 7]
  ),
  -- Minutes since midnight, in the venue's local time. Ending at or before the
  -- start means the next day.
  starts_at integer NOT NULL CHECK (starts_at BETWEEN 0 AND 1439),
  ends_at integer NOT NULL CHECK (ends_at BETWEEN 0 AND 1439),
  -- From one round to the next. NULL for one round a day.
  every_minutes integer CHECK (every_minutes BETWEEN 15 AND 1439),
  -- When the tasks or the times last changed.
  changed_at timestamptz NOT NULL DEFAULT now()
);

-- What is done. Rows go away after a while, see checklistHistory in
-- tavern_core.
CREATE TABLE checklist_ticks (
  checklist_id uuid NOT NULL REFERENCES checklists (id) ON DELETE CASCADE,
  -- The round, by the day that it belongs to and the minutes from the start of
  -- that day. From 1440 on, that is after midnight.
  day date NOT NULL,
  start_minute integer NOT NULL CHECK (start_minute BETWEEN 0 AND 2879),
  -- The text of the task then, because admins can change it.
  task text NOT NULL,
  done_by uuid REFERENCES accounts (id) ON DELETE SET NULL,
  done_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (checklist_id, day, start_minute, task)
);

CREATE INDEX checklist_ticks_day_idx ON checklist_ticks (day);
CREATE INDEX checklist_ticks_done_by_idx ON checklist_ticks (done_by);

-- The late rounds of checklists that staff were told about, so that nobody hears
-- of one twice. Rows go away with the ticks of that day.
CREATE TABLE checklist_notices (
  checklist_id uuid NOT NULL REFERENCES checklists (id) ON DELETE CASCADE,
  -- The round, as in checklist_ticks.
  day date NOT NULL,
  start_minute integer NOT NULL CHECK (start_minute BETWEEN 0 AND 2879),
  PRIMARY KEY (checklist_id, day, start_minute)
);

-- Tables that guests want to come to. Rows go away soon after, see
-- reservationKeptAfter and closedReservationKept in tavern_core.
CREATE TABLE reservations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- The guest's app has the token. Here is only its SHA-256 hash.
  token_hash bytea NOT NULL UNIQUE CHECK (octet_length(token_hash) = 32),
  -- What the venue's own clock shows then. So it stays 19:00, whatever becomes
  -- of the time zone.
  starts_at timestamp NOT NULL,
  guests integer NOT NULL CHECK (guests > 0),
  name filled_text NOT NULL CHECK (char_length(name) <= 60),
  phone text NOT NULL CHECK (phone ~ '^\+?[0-9]{6,15}$'),
  note filled_text CHECK (char_length(note) <= 300),
  status text NOT NULL DEFAULT 'requested' CHECK (
    status IN ('requested', 'accepted', 'declined', 'cancelled', 'arrived')
  ),
  -- The last time that the status or the table changed.
  changed_at timestamptz NOT NULL,
  -- The table that staff keep free, if they have chosen one.
  table_id uuid REFERENCES venue_tables (id) ON DELETE SET NULL,
  CONSTRAINT reservations_table CHECK (
    table_id IS NULL OR status IN ('accepted', 'arrived')
  ),
  -- How to tell the guest what staff have answered, and how far that has come.
  -- Only the message about the latest answer counts, so there is at most one.
  email text CHECK (
    email ~ '^[!-~]+@[!-~]+$' AND char_length(email) <= 254
  ),
  -- One of GuestLanguage. The guest's app may know more than the server.
  language text CHECK (language ~ '^[a-z]{2}$'),
  -- Tells this message from an earlier one that may still be on its way.
  message_id uuid UNIQUE,
  message_channel text CHECK (message_channel IN ('email', 'sms')),
  message_state text CHECK (
    message_state IN ('waiting', 'sending', 'sent', 'failed')
  ),
  -- When to send it, if it is waiting. If it is sending, when it is clear that the
  -- server stopped in the middle of that.
  message_due_at timestamptz,
  message_tries integer NOT NULL DEFAULT 0 CHECK (message_tries >= 0),
  CONSTRAINT reservations_message CHECK (
    (message_id IS NULL) = (message_state IS NULL)
    AND (message_id IS NULL) = (message_channel IS NULL)
    AND coalesce(message_state IN ('waiting', 'sending'), false) = (message_due_at IS NOT NULL)
    AND (message_channel = 'email' AND email IS NULL) IS NOT TRUE
  )
);

CREATE INDEX reservations_table_id_idx ON reservations (table_id);

-- What admins have turned on or off in the staff app. Where a feature has no row,
-- the server's own settings decide.
CREATE TABLE feature_switches (
  -- One of TavernFeature. A server that does not know it leaves it alone.
  feature filled_text PRIMARY KEY,
  is_on boolean NOT NULL
);

-- What the features need to know, as far as admins have entered it in the staff
-- app. The server's own settings say the rest.
CREATE TABLE feature_details (
  -- There is only one.
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  -- Such as Europe/London.
  time_zone filled_text,
  -- Where to forecast the weather, in degrees.
  weather_latitude double precision CHECK (weather_latitude BETWEEN -90 AND 90),
  weather_longitude double precision
    CHECK (weather_longitude BETWEEN -180 AND 180),
  -- One of WeatherSource.
  weather_source filled_text,
  CHECK ((weather_latitude IS NULL) = (weather_longitude IS NULL))
);

-- Hours in which things on the menu cost less, in the venue's local time.
CREATE TABLE happy_hours (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- The days on which it starts. Day 0 is Monday.
  weekdays integer[] NOT NULL CHECK (
    cardinality(weekdays) BETWEEN 1 AND 7
    AND array_position(weekdays, NULL) IS NULL
    AND weekdays <@ ARRAY[0, 1, 2, 3, 4, 5, 6]
  ),
  -- Minutes since midnight. Ending at or before the start means the next day.
  starts_at integer NOT NULL CHECK (starts_at BETWEEN 0 AND 1439),
  ends_at integer NOT NULL CHECK (ends_at BETWEEN 0 AND 1439),
  percent_off integer NOT NULL CHECK (percent_off BETWEEN 1 AND 100),
  -- The ids of menu categories, or NULL for the whole menu. They are no foreign
  -- keys: an import replaces every category, and most come back with the same
  -- id. One that is gone counts for nothing.
  category_ids text[] CHECK (
    cardinality(category_ids) > 0 AND array_position(category_ids, NULL) IS NULL
  )
);

-- What staff changed that no other table remembers, such as on the menu, for the
-- activity log. Rows are only added.
CREATE TABLE staff_changes (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  -- One of ActivityKind in tavern_protocol. A newer server may know more.
  kind filled_text NOT NULL,
  -- ActivityChangeDto in tavern_protocol, with names as they were then.
  details jsonb NOT NULL CHECK (jsonb_typeof(details) = 'object'),
  account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  -- Not now(), because changes can wait for each other after they began.
  changed_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE INDEX staff_changes_account_id_idx ON staff_changes (account_id);

-- The browsers of guests who want to hear about a takeaway order. A row goes away
-- when the order is over.
CREATE TABLE order_notices (
  order_id uuid PRIMARY KEY REFERENCES orders (id) ON DELETE CASCADE,
  endpoint text NOT NULL CHECK (char_length(endpoint) <= 1024),
  p256dh text NOT NULL CHECK (char_length(p256dh) <= 100),
  auth text NOT NULL CHECK (char_length(auth) <= 100),
  -- The language that the guest has chosen, one of GuestLanguage in tavern_core.
  language text NOT NULL CHECK (char_length(language) <= 10),
  -- What the guest has not been told yet, and since when.
  news text CHECK (news IN ('ready', 'cancelled')),
  news_at timestamptz,
  CHECK ((news IS NULL) = (news_at IS NULL))
);

-- When guests can order what is in a category, in the venue's local time. One
-- without any row is there all the time.
CREATE TABLE menu_category_hours (
  category_id menu_id NOT NULL REFERENCES menu_categories (id) ON DELETE CASCADE,
  position integer NOT NULL,
  -- The days on which they start. Day 0 is Monday.
  weekdays integer[] NOT NULL CHECK (
    cardinality(weekdays) BETWEEN 1 AND 7
    AND array_position(weekdays, NULL) IS NULL
    AND weekdays <@ ARRAY[0, 1, 2, 3, 4, 5, 6]
  ),
  -- Minutes since midnight. Ending at or before the start means the next day.
  starts_at integer NOT NULL CHECK (starts_at BETWEEN 0 AND 1439),
  ends_at integer NOT NULL CHECK (ends_at BETWEEN 0 AND 1439),
  PRIMARY KEY (category_id, position)
);
