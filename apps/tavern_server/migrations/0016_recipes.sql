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
