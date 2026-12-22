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
