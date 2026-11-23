exports.up = (pgm) => {
  pgm.sql(`
    CREATE FUNCTION ride_route_point_valid(value jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE AS $$
    BEGIN
      IF jsonb_typeof(value) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
      IF value - ARRAY['latitude', 'longitude'] <> '{}'::jsonb OR
         jsonb_typeof(value->'latitude') IS DISTINCT FROM 'number' OR
         jsonb_typeof(value->'longitude') IS DISTINCT FROM 'number' THEN RETURN false; END IF;
      RETURN (value->>'latitude')::numeric BETWEEN -90 AND 90 AND
             (value->>'longitude')::numeric BETWEEN -180 AND 180;
    END $$;
    CREATE FUNCTION ride_route_plan_valid(value jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE AS $$
    DECLARE waypoint jsonb;
    BEGIN
      IF jsonb_typeof(value) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
      IF NOT value ?& ARRAY['destination', 'breakpoints'] OR
         value - ARRAY['destination', 'breakpoints'] <> '{}'::jsonb OR
         jsonb_typeof(value->'breakpoints') IS DISTINCT FROM 'array' THEN RETURN false; END IF;
      IF value->'destination' <> 'null'::jsonb AND NOT ride_route_point_valid(value->'destination') THEN RETURN false; END IF;
      FOR waypoint IN SELECT jsonb_array_elements(value->'breakpoints') LOOP
        IF NOT ride_route_point_valid(waypoint) THEN RETURN false; END IF;
      END LOOP;
      RETURN true;
    END $$;
    ALTER TABLE rides
      ADD COLUMN route_plan jsonb NOT NULL DEFAULT '{"destination":null,"breakpoints":[]}'::jsonb,
      ADD COLUMN route_revision integer NOT NULL DEFAULT 0 CHECK (route_revision >= 0),
      ADD CONSTRAINT rides_route_plan_check CHECK (ride_route_plan_valid(route_plan));
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE rides IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM rides WHERE route_revision <> 0 OR route_plan <> '{"destination":null,"breakpoints":[]}'::jsonb) THEN
        RAISE EXCEPTION 'Route rollback requires only untouched route plans';
      END IF;
    END $$;
    ALTER TABLE rides DROP CONSTRAINT rides_route_plan_check, DROP COLUMN route_plan, DROP COLUMN route_revision;
    DROP FUNCTION ride_route_plan_valid(jsonb);
    DROP FUNCTION ride_route_point_valid(jsonb);
  `);
};
