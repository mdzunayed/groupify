// Stop names (ADR-069): a destination or breakpoint may carry an optional `name`. The check mirrors the API's rule
// exactly (Unicode NFC, no surrounding whitespace as JavaScript trims it, 1-80 code points, no control characters),
// so every stored name reads back through the API unchanged. String.raw keeps the regular expression escapes for
// PostgreSQL.
exports.up = (pgm) => {
  pgm.sql(String.raw`
    CREATE OR REPLACE FUNCTION ride_route_point_valid(value jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE AS $$
    DECLARE label text;
    BEGIN
      IF jsonb_typeof(value) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
      IF value - ARRAY['latitude', 'longitude', 'name'] <> '{}'::jsonb OR
         jsonb_typeof(value->'latitude') IS DISTINCT FROM 'number' OR
         jsonb_typeof(value->'longitude') IS DISTINCT FROM 'number' THEN RETURN false; END IF;
      IF value ? 'name' THEN
        IF jsonb_typeof(value->'name') IS DISTINCT FROM 'string' THEN RETURN false; END IF;
        label := value->>'name';
        IF char_length(label) NOT BETWEEN 1 AND 80 OR label IS NOT NFC NORMALIZED OR
           label ~ '[\u0001-\u001f\u007f-\u009f]' OR
           label ~ '^[    -     　﻿]' OR
           label ~ '[    -     　﻿]$' THEN RETURN false; END IF;
      END IF;
      RETURN (value->>'latitude')::numeric BETWEEN -90 AND 90 AND
             (value->>'longitude')::numeric BETWEEN -180 AND 180;
    END $$;
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE rides IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM rides WHERE route_plan->'destination' ? 'name' OR
          EXISTS (SELECT 1 FROM jsonb_array_elements(route_plan->'breakpoints') AS stop WHERE stop ? 'name')) THEN
        RAISE EXCEPTION 'Stop name rollback requires routes without stop names';
      END IF;
    END $$;
    CREATE OR REPLACE FUNCTION ride_route_point_valid(value jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE AS $$
    BEGIN
      IF jsonb_typeof(value) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
      IF value - ARRAY['latitude', 'longitude'] <> '{}'::jsonb OR
         jsonb_typeof(value->'latitude') IS DISTINCT FROM 'number' OR
         jsonb_typeof(value->'longitude') IS DISTINCT FROM 'number' THEN RETURN false; END IF;
      RETURN (value->>'latitude')::numeric BETWEEN -90 AND 90 AND
             (value->>'longitude')::numeric BETWEEN -180 AND 180;
    END $$;
  `);
};
