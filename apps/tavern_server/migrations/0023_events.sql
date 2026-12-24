-- What happens at the venue, in its local time.
CREATE TABLE venue_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title localized_text NOT NULL,
  description localized_text,
  day date NOT NULL CHECK (day BETWEEN '2000-01-01' AND '9999-12-31'),
  -- Minutes since midnight. Ending at or before the start means the next day,
  -- and NULL that nobody knows.
  starts_at integer NOT NULL CHECK (starts_at BETWEEN 0 AND 1439),
  ends_at integer CHECK (ends_at BETWEEN 0 AND 1439),
  -- Whether guests can see it.
  is_published boolean NOT NULL
);

CREATE INDEX venue_events_day_idx ON venue_events (day);

-- Photos that belong together.
CREATE TABLE galleries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  position bigint GENERATED ALWAYS AS IDENTITY,
  title localized_text NOT NULL,
  is_published boolean NOT NULL
);

-- JPEG files without anything but the picture. Each belongs to one event or
-- one gallery, and goes with it.
CREATE TABLE photos (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  position bigint GENERATED ALWAYS AS IDENTITY,
  -- An event has at most one.
  event_id uuid CONSTRAINT photos_event_id_key UNIQUE
    REFERENCES venue_events (id) ON DELETE CASCADE,
  gallery_id uuid REFERENCES galleries (id) ON DELETE CASCADE,
  width integer NOT NULL CHECK (width > 0),
  height integer NOT NULL CHECK (height > 0),
  file bytea NOT NULL CHECK (octet_length(file) BETWEEN 1 AND 1048576),
  -- The same photo with few pixels.
  small_file bytea NOT NULL CHECK (
    octet_length(small_file) BETWEEN 1 AND 102400
  ),
  CHECK (num_nonnulls(event_id, gallery_id) = 1)
);

CREATE INDEX photos_gallery_id_idx ON photos (gallery_id, position);

-- They are compressed already.
ALTER TABLE photos
  ALTER COLUMN file SET STORAGE EXTERNAL,
  ALTER COLUMN small_file SET STORAGE EXTERNAL;
