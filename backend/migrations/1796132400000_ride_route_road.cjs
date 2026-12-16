// Road routes (ADR-070): the road between consecutive stops, which the leader's phone gets from Geoapify and saves with
// the route. A route has one leg for each pair of consecutive stops (the breakpoints in order, then the destination),
// each with its distance in metres and its line as an encoded polyline with six decimal places. The API decodes and
// checks every point; this check keeps the stored shape, the sizes and the leg count in step with the plan.
exports.up = (pgm) => {
  pgm.sql(`
    CREATE FUNCTION ride_route_road_valid(road jsonb, plan jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE AS $$
    DECLARE leg jsonb; stops integer; characters integer := 0;
    BEGIN
      IF road IS NULL THEN RETURN true; END IF;
      IF jsonb_typeof(road) IS DISTINCT FROM 'object' OR NOT road ?& ARRAY['mode', 'legs'] OR
         road - ARRAY['mode', 'legs'] <> '{}'::jsonb THEN RETURN false; END IF;
      IF jsonb_typeof(road->'mode') IS DISTINCT FROM 'string' OR jsonb_typeof(road->'legs') IS DISTINCT FROM 'array' THEN
        RETURN false;
      END IF;
      IF road->>'mode' NOT IN ('motorcycle', 'bicycle') THEN RETURN false; END IF;
      IF jsonb_typeof(plan) IS DISTINCT FROM 'object' OR jsonb_typeof(plan->'breakpoints') IS DISTINCT FROM 'array' THEN
        RETURN false;
      END IF;
      stops := jsonb_array_length(plan->'breakpoints') + CASE WHEN plan->'destination' = 'null'::jsonb THEN 0 ELSE 1 END;
      IF stops < 2 OR jsonb_array_length(road->'legs') <> stops - 1 THEN RETURN false; END IF;
      FOR leg IN SELECT jsonb_array_elements(road->'legs') LOOP
        IF jsonb_typeof(leg) IS DISTINCT FROM 'object' OR NOT leg ?& ARRAY['distanceMeters', 'points'] OR
           leg - ARRAY['distanceMeters', 'points'] <> '{}'::jsonb THEN RETURN false; END IF;
        IF jsonb_typeof(leg->'distanceMeters') IS DISTINCT FROM 'number' OR
           jsonb_typeof(leg->'points') IS DISTINCT FROM 'string' THEN RETURN false; END IF;
        IF (leg->>'distanceMeters')::numeric NOT BETWEEN 0 AND 20000000 OR (leg->>'distanceMeters')::numeric % 1 <> 0 OR
           (leg->>'points') COLLATE "C" !~ '^[?-~]{4,}$' THEN RETURN false; END IF;
        characters := characters + char_length(leg->>'points');
      END LOOP;
      RETURN characters <= 60000;
    END $$;
    ALTER TABLE rides
      ADD COLUMN route_road jsonb,
      ADD CONSTRAINT rides_route_road_check CHECK (ride_route_road_valid(route_road, route_plan));
  `);
};

exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE rides IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM rides WHERE route_road IS NOT NULL) THEN
        RAISE EXCEPTION 'Road route rollback requires rides without saved road routes';
      END IF;
    END $$;
    ALTER TABLE rides DROP CONSTRAINT rides_route_road_check, DROP COLUMN route_road;
    DROP FUNCTION ride_route_road_valid(jsonb, jsonb);
  `);
};
