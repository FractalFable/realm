-- The whole schema after all migrations, for reading. A test compares the two,
-- so change this file together with every new migration.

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
  name localized_text NOT NULL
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
