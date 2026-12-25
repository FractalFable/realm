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
