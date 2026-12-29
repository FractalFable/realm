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
