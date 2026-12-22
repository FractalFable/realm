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
