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
