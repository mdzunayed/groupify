// Saved routes (ADR-078): a rider keeps a route they like, its stops and the road between them, to plan a later ride
// on it. A saved route is the rider's own, not a community's. It reuses the ride route checks, so a saved route is
// always one a ride can take, and its name follows the stop name rule by checking it as a stop's name.
exports.up = (pgm) => {
  pgm.sql(`
    CREATE TABLE saved_routes (
      id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
      name text NOT NULL CHECK (ride_route_point_valid(jsonb_build_object('latitude', 0, 'longitude', 0, 'name', name))),
      route_plan jsonb NOT NULL CHECK (ride_route_plan_valid(route_plan) AND
        (route_plan->'destination' <> 'null'::jsonb OR jsonb_array_length(route_plan->'breakpoints') > 0)),
      route_road jsonb,
      created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
      CONSTRAINT saved_routes_road_check CHECK (ride_route_road_valid(route_road, route_plan))
    );
    CREATE INDEX saved_routes_account_idx ON saved_routes(account_id, created_at);
  `);
};

// Riders' saved routes are not discarded as a rollback shortcut.
exports.down = (pgm) => {
  pgm.sql(`
    LOCK TABLE saved_routes IN ACCESS EXCLUSIVE MODE;
    DO $$ BEGIN
      IF EXISTS (SELECT 1 FROM saved_routes) THEN
        RAISE EXCEPTION 'Saved route rollback requires no saved routes';
      END IF;
    END $$;
    DROP TABLE saved_routes;
  `);
};
