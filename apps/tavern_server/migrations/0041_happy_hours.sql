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

-- What one piece would have cost without a discount, or NULL if there was none.
-- It is only to show. unit_price_minor_units is what counts.
ALTER TABLE order_lines ADD COLUMN full_price_minor_units bigint
  CONSTRAINT order_lines_full_price
  CHECK (full_price_minor_units > unit_price_minor_units);
