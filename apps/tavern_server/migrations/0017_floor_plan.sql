-- Where it is on the floor plan of its zone, in cells: TableSpot in tavern_core.
-- All NULL if it is not on the plan.
ALTER TABLE venue_tables
  ADD COLUMN plan_x smallint,
  ADD COLUMN plan_y smallint,
  ADD COLUMN plan_width smallint,
  ADD COLUMN plan_height smallint,
  ADD COLUMN plan_shape text,
  ADD CONSTRAINT venue_tables_plan_check CHECK (
    num_nulls(plan_x, plan_y, plan_width, plan_height, plan_shape) = 5
    OR (
      num_nulls(plan_x, plan_y, plan_width, plan_height, plan_shape) = 0
      AND plan_width BETWEEN 2 AND 8 AND plan_height BETWEEN 2 AND 8
      AND plan_x BETWEEN 0 AND 24 - plan_width
      AND plan_y BETWEEN 0 AND 16 - plan_height
      AND plan_shape IN ('rectangle', 'round')
    )
  );
