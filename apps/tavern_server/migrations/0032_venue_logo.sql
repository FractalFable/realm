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
